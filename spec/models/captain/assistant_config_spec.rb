require 'rails_helper'

RSpec.describe Captain::Assistant, type: :model do
  let(:account) { create(:account) }

  describe 'phase 4 config accessors' do
    it 'returns defaults for the runtime settings' do
      assistant = build(:captain_assistant, account: account, config: {})

      expect(assistant.welcome_message).to be_nil
      expect(assistant.resolution_message).to be_nil
      expect(assistant.response_window).to eq('always')
      expect(assistant.audience).to be_nil
      expect(assistant.auto_resolve_after).to eq(60)
      expect(assistant.send_inactivity_resolution_message).to be(true)
      expect(assistant.feature_contact_attributes).to be(false)
    end

    it 'reads configured values including false booleans' do
      assistant = build(:captain_assistant, account: account, config: {
                          'welcome_message' => 'Welcome!',
                          'resolution_message' => 'Closing now.',
                          'response_window' => 'business_hours',
                          'send_inactivity_resolution_message' => false,
                          'feature_contact_attributes' => true,
                          'auto_resolve_after' => 30
                        })

      expect(assistant.welcome_message).to eq('Welcome!')
      expect(assistant.resolution_message).to eq('Closing now.')
      expect(assistant.response_window).to eq('business_hours')
      expect(assistant.send_inactivity_resolution_message).to be(false)
      expect(assistant.feature_contact_attributes).to be(true)
      expect(assistant.auto_resolve_after).to eq(30)
    end

    it 'falls back to the account auto resolve mode and then to evaluated' do
      account.update!(captain_auto_resolve_mode: 'legacy')
      expect(build(:captain_assistant, account: account).auto_resolve_mode).to eq('legacy')

      allow(account).to receive(:captain_auto_resolve_mode).and_return(nil)
      expect(build(:captain_assistant, account: account).auto_resolve_mode).to eq('evaluated')
    end

    it 'validates auto_resolve_after is between 5 and 1440 in steps of 5' do
      expect(build(:captain_assistant, account: account, config: { 'auto_resolve_after' => 4 })).not_to be_valid
      expect(build(:captain_assistant, account: account, config: { 'auto_resolve_after' => 7 })).not_to be_valid
      expect(build(:captain_assistant, account: account, config: { 'auto_resolve_after' => 1445 })).not_to be_valid
      expect(build(:captain_assistant, account: account, config: { 'auto_resolve_after' => 1440 })).to be_valid
      expect(build(:captain_assistant, account: account, config: { 'auto_resolve_after' => 5 })).to be_valid
    end

    it 'validates the audience condition tree' do
      valid_audience = {
        'combinator' => 'all',
        'conditions' => [
          { 'source' => 'contact', 'attribute_key' => 'city', 'operator' => 'equal_to', 'values' => ['Shanghai'] }
        ]
      }
      invalid_audience = { 'combinator' => 'all', 'conditions' => [{ 'attribute_key' => 'city', 'operator' => 'nope' }] }

      expect(build(:captain_assistant, account: account, config: { 'audience' => valid_audience })).to be_valid
      expect(build(:captain_assistant, account: account, config: { 'audience' => invalid_audience })).not_to be_valid
    end
  end
end
