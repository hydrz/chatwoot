require 'rails_helper'
require 'resolv'

RSpec.describe Captain::Documents::PerformSyncJob, type: :job do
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

  def sitemap_xml(*paths)
    urls = paths.map { |path| "<url><loc>https://docs.example.com#{path}</loc></url>" }.join
    "<?xml version=\"1.0\"?><urlset>#{urls}</urlset>"
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    fake_chat.on_ask = lambda do |chat, prompt|
      chat.reply_content = if prompt.include?('new guide content')
                             [{ question: 'New guide question?', answer: 'New guide answer' }].to_json
                           elsif prompt.include?('old guide content')
                             [{ question: 'Old guide question?', answer: 'Old guide answer' }].to_json
                           elsif prompt.include?('new page content')
                             [{ question: 'New page question?', answer: 'New page answer' }].to_json
                           elsif prompt.include?('old page content')
                             [{ question: 'Old page question?', answer: 'Old page answer' }].to_json
                           else
                             [{ question: 'Root question?', answer: 'Root answer' }].to_json
                           end
    end
  end

  def run_pending_faq_generation
    perform_enqueued_jobs(only: Captain::Documents::ResponseBuilderJob)
    perform_enqueued_jobs(only: Captain::Llm::UpdateEmbeddingJob)
  end

  it 'rebuilds FAQs only for pages whose content changed' do
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(body: sitemap_xml('/', '/guide'))
    stub_request(:get, root_url).to_return(body: html_page('Home', 'root content'))
    stub_request(:get, 'https://docs.example.com/guide').to_return(
      { body: html_page('Guide', 'old guide content') },
      { body: html_page('Guide', 'new guide content') }
    )

    Captain::Documents::CrawlJob.perform_now(document)
    run_pending_faq_generation
    root_response = document.reload.assistant_responses.first
    guide_document = Captain::Document.find_by!(assistant_id: assistant.id, external_link: 'https://docs.example.com/guide')
    expect(guide_document.assistant_responses.pluck(:question)).to eq(['Old guide question?'])

    described_class.perform_now(document)

    expect(Captain::Documents::ResponseBuilderJob).to have_been_enqueued.with(guide_document)
    expect(Captain::Documents::ResponseBuilderJob).not_to have_been_enqueued.with(document)
    expect(guide_document.reload.content).to include('new guide content')
    expect(document.reload).to have_attributes(sync_status: 'synced', last_sync_attempted_at: be_present)

    run_pending_faq_generation

    expect(guide_document.reload.assistant_responses.pluck(:question)).to eq(['New guide question?'])
    expect(document.reload.assistant_responses.pluck(:id, :question)).to eq([[root_response.id, 'Root question?']])
  end

  it 'adds new pages and removes disappeared pages' do
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(
      { body: sitemap_xml('/', '/old') },
      { body: sitemap_xml('/', '/new') }
    )
    stub_request(:get, root_url).to_return(body: html_page('Home', 'root content'))
    stub_request(:get, 'https://docs.example.com/old').to_return(body: html_page('Old', 'old page content'))
    stub_request(:get, 'https://docs.example.com/new').to_return(body: html_page('New', 'new page content'))

    Captain::Documents::CrawlJob.perform_now(document)
    run_pending_faq_generation
    old_document = Captain::Document.find_by!(assistant_id: assistant.id, external_link: 'https://docs.example.com/old')

    described_class.perform_now(document)

    expect(Captain::Document.exists?(old_document.id)).to be(false)
    new_document = Captain::Document.find_by!(assistant_id: assistant.id, external_link: 'https://docs.example.com/new')
    expect(new_document.status).to eq('available')
    expect(new_document.metadata['crawl_root']).to eq(root_url)
    expect(Captain::Documents::ResponseBuilderJob).to have_been_enqueued.with(new_document)

    run_pending_faq_generation

    expect(new_document.reload.assistant_responses.pluck(:question)).to eq(['New page question?'])
  end

  it 'marks a failed sync without raising' do
    stub_request(:get, root_url).to_return(status: 404)

    expect { described_class.perform_now(document) }.not_to raise_error

    document.reload
    expect(document.sync_status).to eq('failed')
    expect(document.last_sync_attempted_at).to be_present
    expect(document.metadata['last_sync_error_code']).to eq('not_found')
    expect(document.metadata['last_sync_error']).to be_present
  end
end
