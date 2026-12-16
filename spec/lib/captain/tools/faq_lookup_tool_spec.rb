require 'rails_helper'

RSpec.describe Captain::Tools::FaqLookupTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:tool) { described_class.new(assistant) }
  let(:embedding) { Array.new(1536, 0.1) }

  before do
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
  end

  it 'describes the query parameter' do
    expect(tool.name).to eq('faq_lookup')
    expect(tool.parameters_schema.fetch('properties')).to have_key('query')
    expect(tool.parameters_schema['required']).to eq(['query'])
  end

  it 'returns formatted FAQ matches for the query' do
    response = build(:captain_assistant_response, assistant: assistant, question: 'How do I reset it?', answer: 'Use the link.')
    allow(Captain::AssistantResponse).to receive(:search).with(assistant, embedding).and_return([response])

    result = tool.execute(query: 'change my password')

    expect(result).to include('Question: How do I reset it?')
    expect(result).to include('Answer: Use the link.')
  end

  it 'reports when no FAQ matches are found' do
    allow(Captain::AssistantResponse).to receive(:search).with(assistant, embedding).and_return([])

    expect(tool.execute(query: 'refund policy')).to eq('No relevant FAQs found for: refund policy')
  end
end
