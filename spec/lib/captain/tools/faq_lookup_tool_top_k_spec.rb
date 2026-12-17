require 'rails_helper'

RSpec.describe Captain::Tools::FaqLookupTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:embedding) { Array.new(1536, 0.1) }

  before do
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
  end

  it 'passes a custom top_k through to AssistantResponse.search' do
    response = build(:captain_assistant_response, assistant: assistant, account: account,
                                                  question: 'How do I reset it?', answer: 'Use the link.')
    allow(Captain::AssistantResponse).to receive(:search).with(assistant, embedding, limit: 10).and_return([response])

    result = described_class.new(assistant, top_k: 10).execute(query: 'password')

    expect(Captain::AssistantResponse).to have_received(:search).with(assistant, embedding, limit: 10)
    expect(result).to include('Use the link.')
  end
end
