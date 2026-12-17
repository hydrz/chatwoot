require 'rails_helper'
require 'resolv'

RSpec.describe Captain::Tools::FaqLookupTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:embedding) { Array.new(1536, 0.1) }

  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
  end

  it 'includes the source document information for citable public documents' do
    document = create(:captain_document, assistant: assistant, account: account, name: 'Password Guide',
                                         external_link: 'https://docs.example.com/password', skip_processing: true)
    faq = build(:captain_assistant_response, assistant: assistant, account: account, documentable: document,
                                             question: 'Reset password?', answer: 'Use the link.')
    allow(Captain::AssistantResponse).to receive(:search).and_return([faq])

    result = described_class.new(assistant).execute(query: 'password')

    expect(result).to include('Source: Password Guide https://docs.example.com/password')
  end

  it 'omits source information for PDF and private documents' do
    pdf_document = create(:captain_document, assistant: assistant, account: account, name: 'Manual',
                                             external_link: 'PDF: manual.pdf', skip_processing: true)
    private_document = create(:captain_document, assistant: assistant, account: account, name: 'Internal',
                                                 external_link: 'http://10.0.0.5/internal', skip_processing: true)
    faq = build(:captain_assistant_response, assistant: assistant, account: account, documentable: pdf_document)
    private_faq = build(:captain_assistant_response, assistant: assistant, account: account,
                                                        documentable: private_document)
    allow(Captain::AssistantResponse).to receive(:search).and_return([faq, private_faq])

    result = described_class.new(assistant).execute(query: 'help')

    expect(result).not_to include('Source:')
  end
end
