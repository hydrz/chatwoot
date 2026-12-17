require 'rails_helper'

RSpec.describe Captain::EngagementService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:assistant) { create(:captain_assistant, account: account) }

  it 'respects the response window' do
    assistant.update!(config: assistant.config.merge('response_window' => 'business_hours'))
    allow(inbox).to receive(:working_now?).and_return(false)

    expect(described_class.new(assistant: assistant, conversation: conversation).engages?).to be(false)

    assistant.update!(config: assistant.config.merge('response_window' => 'outside_business_hours'))
    expect(described_class.new(assistant: assistant, conversation: conversation).engages?).to be(true)
  end

  it 'respects the audience tree' do
    assistant.update!(config: assistant.config.merge(
      'audience' => {
        'combinator' => 'all',
        'conditions' => [
          { 'source' => 'contact', 'attribute_key' => 'city', 'operator' => 'equal_to', 'values' => ['上海'] }
        ]
      }
    ))
    conversation.contact.update!(custom_attributes: { 'city' => '北京' })

    expect(assistant.engages?(conversation)).to be(false)

    conversation.contact.update!(custom_attributes: { 'city' => '上海' })
    expect(assistant.engages?(conversation)).to be(true)
  end
end
