require 'rails_helper'
require 'resolv'

RSpec.describe Captain::Documents::CrawlJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:embedding) { Array.new(1536, 0.1) }
  let(:root_url) { 'https://docs.example.com/' }
  let!(:document) do
    create(:captain_document, assistant: assistant, account: account, external_link: root_url, content: nil,
                              name: 'Docs', skip_processing: true)
  end

  def html_page(title, body)
    "<html><head><title>#{title}</title></head><body><main><h1>#{title}</h1><p>#{body}</p></main></body></html>"
  end

  def stub_site
    sitemap = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <url><loc>https://docs.example.com/</loc></url>
        <url><loc>https://docs.example.com/guide</loc></url>
      </urlset>
    XML
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(body: sitemap)
    stub_request(:get, root_url).to_return(body: html_page('Home', 'Root page information'))
    stub_request(:get, 'https://docs.example.com/guide')
      .to_return(body: html_page('Guide', 'Guide page information'))
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    fake_chat.on_ask = lambda do |chat, prompt|
      question = prompt.include?('Guide page information') ? 'What is in the guide?' : 'What is on the home page?'
      chat.reply_content = [{ question: question, answer: 'Answer from the page' }].to_json
    end
    stub_site
  end

  it 'creates child documents and marks crawled pages available' do
    described_class.perform_now(document)
    document.reload
    child = Captain::Document.find_by!(assistant_id: assistant.id, external_link: 'https://docs.example.com/guide')

    expect(document).to be_available
    expect(document.sync_status).to eq('synced')
    expect(document.last_synced_at).to be_present
    expect(document.content).to include('Root page information')
    expect(document.content.length).to be <= 15_000
    expect(child).to have_attributes(status: 'available', sync_status: 'synced',
                                     metadata: include('crawl_root' => root_url))
    expect(child.content).to include('Guide page information')
  end

  it 'enqueues FAQ generation for every page and stores embeddings' do
    described_class.perform_now(document)
    child = Captain::Document.find_by!(assistant_id: assistant.id, external_link: 'https://docs.example.com/guide')

    expect(Captain::Documents::ResponseBuilderJob).to have_been_enqueued.with(document)
    expect(Captain::Documents::ResponseBuilderJob).to have_been_enqueued.with(child)

    perform_enqueued_jobs(only: Captain::Documents::ResponseBuilderJob)
    perform_enqueued_jobs(only: Captain::Llm::UpdateEmbeddingJob)

    expect(document.reload.assistant_responses.count).to eq(1)
    expect(child.reload.assistant_responses.count).to eq(1)
    expect(document.assistant_responses.first.embedding).to be_present
    expect(child.assistant_responses.first.embedding).to be_present
  end

  it 'marks the root document failed without raising when crawling fails' do
    stub_request(:get, root_url).to_return(status: 404)

    expect { described_class.perform_now(document) }.not_to raise_error

    document.reload
    expect(document).to be_in_progress
    expect(document.sync_status).to eq('failed')
    expect(document.metadata['last_sync_error_code']).to eq('not_found')
    expect(document.metadata['last_sync_error']).to be_present
  end
end
