require 'rails_helper'

RSpec.describe Captain::Llm::UpdateEmbeddingJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:embedding) { Array.new(1536, 0.25) }

  it 'generates and stores an embedding for the response' do
    response = create(:captain_assistant_response, assistant: assistant, embedding: nil)
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)

    described_class.perform_now(response)

    expect(embedding_service).to have_received(:call).with("#{response.question}: #{response.answer}")
    expect(response.reload.embedding).to eq(embedding)
  end
end
