require 'rails_helper'

RSpec.describe Captain::InboxAutoResolveJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) do
    create(:captain_assistant, account: account, config: {
             'auto_resolve_mode' => 'legacy',
             'auto_resolve_after' => 30,
             'resolution_message' => 'This conversation will now be closed.',
             'send_inactivity_resolution_message' => true
           })
  end
  let(:inbox) { create(:inbox, account: account) }
  let!(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending, last_activity_at: 2.hours.ago) }
  let(:fake_chat) { FakeLlmChat.new }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  def apply_mode(mode)
    assistant.update!(config: assistant.config.merge('auto_resolve_mode' => mode))
  end

  it 'resolves an inactive conversation in legacy mode and sends the resolution message' do
    described_class.perform_now(inbox)

    expect(conversation.reload).to be_resolved
    message = conversation.messages.where(message_type: :outgoing, private: false).last
    expect(message.content).to eq('This conversation will now be closed.')
    expect(message.sender).to eq(assistant)
    expect(ConversationOutcome.find_by!(conversation_id: conversation.id).resolved_at).to be_present
  end

  it 'does not send the resolution message when disabled' do
    assistant.update!(config: assistant.config.merge('send_inactivity_resolution_message' => false))

    described_class.perform_now(inbox)

    expect(conversation.reload).to be_resolved
    expect(conversation.messages.where(message_type: :outgoing, private: false)).to be_empty
  end

  it 'resolves when evaluation returns resolve' do
    apply_mode('evaluated')
    fake_chat.reply_content = '{"outcome":"resolve"}'

    described_class.perform_now(inbox)

    expect(conversation.reload).to be_resolved
    expect(conversation.additional_attributes['waiting_on_customer']).to be_nil
    expect(ConversationOutcome.find_by!(conversation_id: conversation.id).resolved_at).to be_present
  end

  it 'resolves and marks waiting_on_customer when evaluation returns waiting' do
    apply_mode('evaluated')
    fake_chat.reply_content = '{"outcome":"waiting"}'

    described_class.perform_now(inbox)

    expect(conversation.reload).to be_resolved
    expect(conversation.additional_attributes['waiting_on_customer']).to be(true)
  end

  it 'hands off when evaluation returns handoff' do
    apply_mode('evaluated')
    fake_chat.reply_content = '{"outcome":"handoff"}'

    described_class.perform_now(inbox)

    expect(conversation.reload).to be_open
    expect(conversation.messages.where(private: true).last.content).to include('AI handoff')
    outcome = ConversationOutcome.find_by!(conversation_id: conversation.id)
    expect(outcome.handoff_at).to be_present
  end

  it 'skips a conversation that received a new message during evaluation' do
    apply_mode('evaluated')
    fake_chat.on_ask = lambda do |chat, _prompt|
      create(:message, conversation: conversation, inbox: inbox, account: account,
                       message_type: :incoming, content: 'Still here')
      chat.reply_content = '{"outcome":"resolve"}'
    end

    described_class.perform_now(inbox)

    expect(conversation.reload).to be_pending
  end

  it 'does nothing when auto resolve is disabled' do
    apply_mode('disabled')
    expect(Llm::Config).not_to receive(:with_api_key)

    described_class.perform_now(inbox)

    expect(conversation.reload).to be_pending
    expect(conversation.messages.count).to eq(0)
  end
end
