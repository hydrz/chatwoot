require 'rails_helper'

RSpec.describe Captain::Assistant::ConversationFaqService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'feature_faq' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :resolved) }
  let(:embedding) { Array.new(1536, 0.1) }
  let(:embedding_service) { instance_double(Captain::Llm::EmbeddingService, call: embedding) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:candidate) do
    {
      question: 'How do I reset my password?',
      answer: 'Use the Forgot password link on the login page.',
      language: 'en'
    }
  end

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: candidate[:question])
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :outgoing, content: candidate[:answer])
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original
  end

  def stub_generation(matching_same: true)
    fake_chat.on_ask = lambda do |chat, _prompt|
      chat.reply_content = if chat.instructions.include?('strict JSON array')
                             [candidate].to_json
                           else
                             { same: matching_same }.to_json
                           end
    end
  end

  describe '#perform' do
    it 'creates an open suggestion with an embedding and attached observation' do
      stub_generation
      result = nil

      expect do
        result = described_class.new(conversation: conversation).perform
      end.to change(Captain::FaqSuggestion, :count).by(1).and change(Captain::FaqObservation, :count).by(1)

      suggestion = Captain::FaqSuggestion.last
      observation = Captain::FaqObservation.last
      expect(result).to eq(created: 1, attached: 0, discarded: 0)
      expect(suggestion).to have_attributes(
        question: candidate[:question], answer: candidate[:answer], language: 'en',
        status: 'open', source_count: 1, assistant: assistant, account: account
      )
      expect(suggestion.embedding).to eq(embedding)
      expect(observation).to have_attributes(
        status: 'attached', faq_suggestion: suggestion, conversation: conversation, account: account,
        generated_question: candidate[:question], generated_answer: candidate[:answer], language: 'en'
      )
      expect(Llm::FeatureRouter).to have_received(:resolve)
        .with(feature: 'conversation_faq_generation', account: account)
    end

    it 'parses a fenced JSON array with surrounding text' do
      fake_chat.reply_content = "```json\n#{[{ question: candidate[:question], answer: candidate[:answer], language: 'en' }].to_json}\n```"

      result = described_class.new(conversation: conversation).perform

      expect(result[:created]).to eq(1)
      expect(Captain::FaqSuggestion.last.question).to eq(candidate[:question])
    end

    it 'returns zero stats when generation returns an empty array' do
      fake_chat.reply_content = '[]'

      result = described_class.new(conversation: conversation).perform

      expect(result).to eq(created: 0, attached: 0, discarded: 0)
    end

    it 'skips conversations without a substantive question and reply' do
      sparse_conversation = create(:conversation, account: account, inbox: inbox, status: :resolved)
      create(:message, conversation: sparse_conversation, inbox: inbox, account: account,
                       message_type: :incoming, content: 'Hello?')
      create(:message, conversation: sparse_conversation, inbox: inbox, account: account,
                       message_type: :outgoing, private: true, content: 'Internal note')
      expect(Llm::Config).not_to receive(:with_api_key)

      result = described_class.new(conversation: sparse_conversation).perform

      expect(result).to eq(created: 0, attached: 0, discarded: 0)
    end

    context 'when an open suggestion already has the same embedding' do
      let!(:existing_suggestion) do
        create(:captain_faq_suggestion, assistant: assistant, account: account, language: 'en',
                                        embedding: embedding, source_count: 1)
      end

      before do
        other_conversation = create(:conversation, account: account, inbox: inbox)
        create(:captain_faq_observation, conversation: other_conversation, account: account,
                                         faq_suggestion: existing_suggestion)
      end

      it 'attaches the candidate and increments source count when matching confirms' do
        stub_generation(matching_same: true)

        result = nil
        expect do
          result = described_class.new(conversation: conversation).perform
        end.to not_change(Captain::FaqSuggestion, :count).and change(Captain::FaqObservation, :count).by(1)

        expect(result).to eq(created: 0, attached: 1, discarded: 0)
        expect(existing_suggestion.reload.source_count).to eq(2)
        expect(existing_suggestion.faq_observations.count).to eq(2)
        expect(existing_suggestion.faq_observations.order(:id).last).to be_attached
        expect(Llm::FeatureRouter).to have_received(:resolve)
          .with(feature: 'conversation_faq_matching', account: account)
      end

      it 'creates a new suggestion when matching rejects the candidate' do
        stub_generation(matching_same: false)

        result = nil
        expect do
          result = described_class.new(conversation: conversation).perform
        end.to change(Captain::FaqSuggestion, :count).by(1).and change(Captain::FaqObservation, :count).by(1)

        expect(result).to eq(created: 1, attached: 0, discarded: 0)
        expect(existing_suggestion.reload.source_count).to eq(1)
      end

      it 'does not duplicate the attached observation for the same conversation' do
        stub_generation(matching_same: true)
        described_class.new(conversation: conversation).perform

        result = nil
        expect do
          result = described_class.new(conversation: conversation).perform
        end.to not_change(Captain::FaqObservation, :count)

        expect(result).to eq(created: 0, attached: 0, discarded: 0)
        expect(existing_suggestion.reload.source_count).to eq(2)
        expect(existing_suggestion.faq_observations.where(conversation: conversation).count).to eq(1)
      end
    end

    context 'when a dismissed suggestion already has the same embedding' do
      let!(:dismissed_suggestion) do
        create(:captain_faq_suggestion, assistant: assistant, account: account, language: 'en',
                                        embedding: embedding, status: :dismissed, source_count: 2)
      end

      it 'records a discarded observation without creating a suggestion or counting' do
        stub_generation(matching_same: true)

        result = nil
        expect do
          result = described_class.new(conversation: conversation).perform
        end.to not_change(Captain::FaqSuggestion, :count).and change(Captain::FaqObservation, :count).by(1)

        observation = Captain::FaqObservation.last
        expect(result).to eq(created: 0, attached: 0, discarded: 1)
        expect(observation).to have_attributes(status: 'discarded', faq_suggestion: dismissed_suggestion)
        expect(dismissed_suggestion.reload.source_count).to eq(2)
      end
    end

    context 'when an approved FAQ already has the same embedding' do
      let!(:approved_faq) do
        create(:captain_assistant_response, assistant: assistant, account: account, embedding: embedding)
      end

      it 'records a discarded observation with no linked suggestion' do
        stub_generation(matching_same: true)

        result = nil
        expect do
          result = described_class.new(conversation: conversation).perform
        end.to not_change(Captain::FaqSuggestion, :count).and change(Captain::FaqObservation, :count).by(1)

        observation = Captain::FaqObservation.last
        expect(result).to eq(created: 0, attached: 0, discarded: 1)
        expect(observation).to have_attributes(status: 'discarded', faq_suggestion: nil)
        expect(approved_faq.reload.question).to be_present
      end
    end
  end
end
