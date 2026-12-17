require 'rails_helper'

RSpec.describe Captain::FaqSuggestion, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:embedding) { Array.new(1536, 0.1) }

  describe 'validations' do
    it 'requires question, answer, and language' do
      suggestion = build(:captain_faq_suggestion, assistant: assistant, account: account,
                                                  question: '', answer: '', language: '')

      expect(suggestion).not_to be_valid
      expect(suggestion.errors[:question]).to be_present
      expect(suggestion.errors[:answer]).to be_present
      expect(suggestion.errors[:language]).to be_present
    end

    it 'rejects an assistant from another account' do
      suggestion = build(:captain_faq_suggestion, assistant: assistant, account: create(:account))

      expect(suggestion).not_to be_valid
      expect(suggestion.errors[:assistant]).to include('is invalid')
    end
  end

  describe 'scopes' do
    it 'defaults to open and filters by assistant' do
      open_suggestion = create(:captain_faq_suggestion, assistant: assistant)
      dismissed_suggestion = create(:captain_faq_suggestion, assistant: assistant, status: :dismissed)
      other_assistant = create(:captain_assistant, account: account)
      other_open_suggestion = create(:captain_faq_suggestion, assistant: other_assistant)

      expect(described_class.open).to contain_exactly(open_suggestion, other_open_suggestion)
      expect(described_class.for_assistant(assistant)).to contain_exactly(open_suggestion, dismissed_suggestion)
    end

    it 'orders by source count then creation time' do
      older = create(:captain_faq_suggestion, assistant: assistant, source_count: 2, created_at: 2.days.ago)
      newer = create(:captain_faq_suggestion, assistant: assistant, source_count: 2, created_at: 1.day.ago)
      most_common = create(:captain_faq_suggestion, assistant: assistant, source_count: 5)

      expect(described_class.ordered).to eq([most_common, newer, older])
    end

    it 'searches question and answer text case-insensitively' do
      question_match = create(:captain_faq_suggestion, assistant: assistant, question: 'How do I reset my Password?')
      answer_match = create(:captain_faq_suggestion, assistant: assistant, answer: 'Use the password reset link.')
      create(:captain_faq_suggestion, assistant: assistant, question: 'Unrelated', answer: 'Unrelated')

      expect(described_class.matching('PASSWORD')).to contain_exactly(question_match, answer_match)
    end
  end

  describe '.search' do
    it 'finds nearest suggestions for the same assistant and language' do
      matching = create(:captain_faq_suggestion, assistant: assistant, language: 'en', embedding: embedding)
      create(:captain_faq_suggestion, assistant: assistant, language: 'es', embedding: embedding)
      other_assistant = create(:captain_assistant, account: account)
      create(:captain_faq_suggestion, assistant: other_assistant, language: 'en', embedding: embedding)

      results = described_class.open.search(assistant, embedding, language: 'en', limit: 5)

      expect(results.map(&:id)).to eq([matching.id])
      expect(results.first.neighbor_distance).to be <= 0.3
    end

    it 'returns no results for a blank embedding' do
      create(:captain_faq_suggestion, assistant: assistant, embedding: embedding)

      expect(described_class.search(assistant, [], language: 'en', limit: 5)).to be_empty
    end
  end

  describe 'associations' do
    it 'destroys dependent observations' do
      suggestion = create(:captain_faq_suggestion, assistant: assistant)
      conversation = create(:conversation, account: account)
      observation = create(:captain_faq_observation, conversation: conversation, faq_suggestion: suggestion)

      suggestion.destroy!

      expect(Captain::FaqObservation.exists?(observation.id)).to be(false)
    end
  end
end
