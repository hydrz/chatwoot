require 'rails_helper'

RSpec.describe Captain::Assistant, type: :model do
  let(:account) { create(:account) }

  describe 'validations' do
    it 'requires a name, description, and account' do
      assistant = build(:captain_assistant, account: account, name: '', description: '')

      expect(assistant).not_to be_valid
      expect(assistant.errors[:name]).to be_present
      expect(assistant.errors[:description]).to be_present
    end

    it 'limits the description length' do
      assistant = build(:captain_assistant, account: account, description: 'a' * 501)

      expect(assistant).not_to be_valid
      expect(assistant.errors[:description]).to be_present
    end
  end

  describe 'config accessors' do
    it 'returns defaults when config is empty' do
      assistant = build(:captain_assistant, account: account, config: {})

      expect(assistant.instructions).to eq('')
      expect(assistant.temperature).to eq(described_class::DEFAULT_TEMPERATURE)
      expect(assistant.feature_citation).to be(false)
      expect(assistant.feature_faq).to be(false)
      expect(assistant.feature_memory).to be(false)
      expect(assistant.product_name).to be_nil
      expect(assistant.handoff_message).to be_nil
    end

    it 'reads configured values' do
      assistant = build(:captain_assistant, account: account, config: {
                          'instructions' => 'Be brief',
                          'temperature' => 0.2,
                          'feature_citation' => true,
                          'feature_faq' => true,
                          'feature_memory' => true,
                          'product_name' => 'Acme',
                          'handoff_message' => 'Connecting you now'
                        })

      expect(assistant.instructions).to eq('Be brief')
      expect(assistant.temperature).to eq(0.2)
      expect(assistant.feature_citation).to be(true)
      expect(assistant.feature_faq).to be(true)
      expect(assistant.feature_memory).to be(true)
      expect(assistant.product_name).to eq('Acme')
      expect(assistant.handoff_message).to eq('Connecting you now')
    end
  end

  describe 'associations' do
    it 'destroys dependent inbox bindings' do
      assistant = create(:captain_assistant, account: account)
      inbox = create(:inbox, account: account)
      create(:captain_inbox, captain_assistant: assistant, inbox: inbox)

      perform_enqueued_jobs { assistant.destroy }

      expect(CaptainInbox.where(captain_assistant_id: assistant.id)).to be_empty
    end
  end
end
