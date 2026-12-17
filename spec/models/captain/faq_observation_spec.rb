require 'rails_helper'

RSpec.describe Captain::FaqObservation, type: :model do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  describe 'validations' do
    it 'requires generated question and answer' do
      observation = build(:captain_faq_observation, conversation: conversation, account: account,
                                                    generated_question: '', generated_answer: '')

      expect(observation).not_to be_valid
      expect(observation.errors[:generated_question]).to be_present
      expect(observation.errors[:generated_answer]).to be_present
    end
  end

  describe 'status' do
    it 'defaults to attached and exposes the enum scopes' do
      observation = create(:captain_faq_observation, conversation: conversation, account: account)

      expect(observation).to be_attached
      expect(described_class.attached).to include(observation)
      expect(observation).not_to be_discarded
    end
  end
end
