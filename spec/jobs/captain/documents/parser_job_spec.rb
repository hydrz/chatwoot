require 'rails_helper'

RSpec.describe Captain::Documents::ParserJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:embedding) { Array.new(1536, 0.1) }

  def build_pdf_document(io, filename: 'sample.pdf')
    document = build(:captain_document, assistant: assistant, account: account, external_link: nil, name: nil,
                                         content: nil, skip_processing: true)
    document.pdf_file.attach(io: io, filename: filename, content_type: 'application/pdf')
    document.save!
    document
  end

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    fake_chat.reply_content = [{ question: 'What does the PDF say?', answer: 'Simple PDF File' }].to_json
  end

  it 'extracts PDF text, marks the document available, and builds FAQs' do
    document = build_pdf_document(File.open(Rails.root.join('spec/assets/sample.pdf'), 'rb'))

    expect { described_class.perform_now(document) }
      .to have_enqueued_job(Captain::Documents::ResponseBuilderJob).with(document)

    document.reload
    expect(document.status).to eq('available')
    expect(document.content).to include('Simple PDF File')

    perform_enqueued_jobs(only: Captain::Documents::ResponseBuilderJob)
    perform_enqueued_jobs(only: Captain::Llm::UpdateEmbeddingJob)

    expect(document.reload.assistant_responses.count).to eq(1)
    expect(document.assistant_responses.first.embedding).to be_present
  end

  it 'reads markdown_file content into the document' do
    document = build(:captain_document, assistant: assistant, account: account, external_link: nil, name: 'notes.md',
                                         content: nil, skip_processing: true)
    document.markdown_file.attach(io: StringIO.new("# Notes\n\nMarkdown body"), filename: 'notes.md',
                                  content_type: 'text/markdown')
    document.save!

    described_class.perform_now(document)

    document.reload
    expect(document.status).to eq('available')
    expect(document.content).to include('# Notes')
    expect(Captain::Documents::ResponseBuilderJob).to have_been_enqueued.with(document)
  end

  it 'records extraction errors without raising or changing status' do
    document = build_pdf_document(StringIO.new('not a valid pdf'))

    expect { described_class.perform_now(document) }.not_to raise_error

    document.reload
    expect(document.status).to eq('in_progress')
    expect(document.content).to be_blank
    expect(document.metadata['last_sync_error_code']).to eq('processing_failed')
    expect(document.metadata['last_sync_error']).to be_present
    expect(Captain::Documents::ResponseBuilderJob).not_to have_been_enqueued
  end
end
