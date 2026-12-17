require 'rails_helper'

RSpec.describe Captain::Documents::ResponseBuilderJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:document) do
    create(:captain_document, assistant: assistant, account: account, external_link: 'https://example.com/docs',
                              content: 'Document content', skip_processing: true)
  end

  it 'replaces existing responses and records generation metadata' do
    old_response = create(:captain_assistant_response, assistant: assistant, account: account, documentable: document,
                                                       question: 'Old question?', answer: 'Old answer')
    generator = instance_double(Captain::Documents::FaqGeneratorService,
                                perform: [{ question: 'New question?', answer: 'New answer' }])
    allow(Captain::Documents::FaqGeneratorService).to receive(:new).with(content: document.content, account: account)
                                                                   .and_return(generator)

    described_class.perform_now(document)

    expect(Captain::AssistantResponse.exists?(old_response.id)).to be(false)
    responses = document.reload.assistant_responses
    expect(responses.count).to eq(1)
    response = responses.first
    expect(response).to have_attributes(
      question: 'New question?', answer: 'New answer', status: 'approved',
      assistant: assistant, account: account, documentable: document
    )
    expect(document.metadata['faq_generation']).to include('count' => 1)
    expect(document.metadata['faq_generation']['generated_at']).to be_present
    expect(Captain::Llm::UpdateEmbeddingJob).to have_been_enqueued.with(response)
  end

  it 'clears existing responses and skips generation when content is blank' do
    create(:captain_assistant_response, assistant: assistant, account: account, documentable: document)
    document.update!(content: nil)
    expect(Captain::Documents::FaqGeneratorService).not_to receive(:new)

    described_class.perform_now(document)

    expect(document.reload.assistant_responses).to be_empty
    expect(document.metadata['faq_generation']).to include('count' => 0)
  end

  it 'uses the paginated generator for PDF documents' do
    pdf_document = create(:captain_document, assistant: assistant, account: account,
                                             external_link: 'PDF: manual_20240101000000.pdf',
                                             content: 'PDF content', skip_processing: true)
    paginated = instance_double(Captain::Documents::PaginatedFaqGeneratorService,
                                perform: [{ question: 'PDF question?', answer: 'PDF answer' }])
    allow(Captain::Documents::PaginatedFaqGeneratorService).to receive(:new)
      .with(content: pdf_document.content, account: account).and_return(paginated)
    expect(Captain::Documents::FaqGeneratorService).not_to receive(:new)

    described_class.perform_now(pdf_document)

    expect(pdf_document.reload.assistant_responses.pluck(:question)).to eq(['PDF question?'])
  end
end
