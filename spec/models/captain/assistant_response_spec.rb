require 'rails_helper'

RSpec.describe Captain::AssistantResponse, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:embedding) { Array.new(1536, 0.1) }

  describe 'validations' do
    it 'uses the assistant account when account is not set' do
      response = build(:captain_assistant_response, assistant: assistant, account: nil)

      expect(response).to be_valid
      expect(response.account).to eq(assistant.account)
    end

    it 'rejects an assistant from another account' do
      response = build(:captain_assistant_response, assistant: assistant, account: create(:account))

      expect(response).not_to be_valid
      expect(response.errors[:assistant]).to include('is invalid')
    end

    it 'requires a question and answer' do
      response = build(:captain_assistant_response, assistant: assistant, question: '', answer: '')

      expect(response).not_to be_valid
      expect(response.errors[:question]).to be_present
      expect(response.errors[:answer]).to be_present
    end
  end

  describe 'status' do
    it 'defaults to approved and exposes the approved scope' do
      response = create(:captain_assistant_response, assistant: assistant)

      expect(response).to be_approved
      expect(described_class.approved).to include(response)
    end
  end

  describe 'embedding' do
    it 'enqueues an embedding update after save' do
      expect do
        create(:captain_assistant_response, assistant: assistant, embedding: nil)
      end.to have_enqueued_job(Captain::Llm::UpdateEmbeddingJob)
    end

    it 'persists a non-empty embedding when the job runs' do
      embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
      allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)

      response = nil
      perform_enqueued_jobs(only: Captain::Llm::UpdateEmbeddingJob) do
        response = create(:captain_assistant_response, assistant: assistant, embedding: nil)
      end

      expect(response.reload.embedding).to eq(embedding)
      expect(embedding_service).to have_received(:call).with("#{response.question}: #{response.answer}")
    end
  end

  describe '.search' do
    it 'finds approved responses for the assistant by embedding similarity' do
      matching = create(:captain_assistant_response, assistant: assistant, embedding: embedding)
      other_assistant = create(:captain_assistant, account: account)
      create(:captain_assistant_response, assistant: other_assistant, embedding: embedding)

      results = described_class.search(assistant, embedding, limit: 5)

      expect(results).to contain_exactly(matching)
    end

    it 'finds approved responses by account' do
      matching = create(:captain_assistant_response, assistant: assistant, embedding: embedding)
      other_account = create(:account)
      other_assistant = create(:captain_assistant, account: other_account)
      create(:captain_assistant_response, assistant: other_assistant, embedding: embedding)

      results = described_class.search(account, embedding, limit: 5)

      expect(results).to contain_exactly(matching)
    end

    it 'returns no results for a blank embedding' do
      create(:captain_assistant_response, assistant: assistant, embedding: embedding)

      expect(described_class.search(assistant, [], limit: 5)).to be_empty
    end
  end
end
