require 'rails_helper'

RSpec.describe Captain::ContactAttributesJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'feature_contact_attributes' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :resolved) }
  let(:fake_chat) { FakeLlmChat.new }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    create(:custom_attribute_definition, account: account, attribute_model: 'contact_attribute',
                                         attribute_key: 'company_size', attribute_display_name: 'Company Size')
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'We have 50 employees.')
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :outgoing, content: 'Thanks for sharing.')
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original
  end

  it 'writes only confident values for defined attributes' do
    fake_chat.reply_content = '{"company_size":"50","unknown_key":"ignored"}'

    expect do
      described_class.perform_now(conversation.id)
    end.to change { conversation.contact.reload.custom_attributes['company_size'] }.from(nil).to('50')
    expect(Llm::FeatureRouter).to have_received(:resolve).with(feature: 'assistant', account: account)
  end

  it 'does nothing when feature_contact_attributes is disabled' do
    assistant.update!(config: assistant.config.merge('feature_contact_attributes' => false))
    expect(Llm::Config).not_to receive(:with_api_key)

    described_class.perform_now(conversation.id)

    expect(conversation.contact.reload.custom_attributes).to eq({})
  end
end
