require 'rails_helper'

RSpec.describe Captain::ContactMemoryJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'feature_memory' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :resolved) }
  let(:fake_chat) { FakeLlmChat.new }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'My company uses the enterprise plan.')
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :outgoing, content: 'Thanks for letting me know.')
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original
  end

  it 'creates a contact note from the conversation when feature_memory is enabled' do
    fake_chat.reply_content = 'Customer uses the enterprise plan.'

    expect do
      described_class.perform_now(conversation.id)
    end.to change { conversation.contact.notes.count }.by(1)

    note = conversation.contact.notes.last
    expect(note.content).to eq('Customer uses the enterprise plan.')
    expect(Llm::FeatureRouter).to have_received(:resolve).with(feature: 'assistant', account: account)
  end

  it 'does not create a note when the LLM has nothing to remember' do
    fake_chat.reply_content = 'NONE'

    expect do
      described_class.perform_now(conversation.id)
    end.not_to change(Note, :count)
  end

  it 'does nothing when feature_memory is disabled' do
    assistant.update!(config: assistant.config.merge('feature_memory' => false))
    expect(Llm::Config).not_to receive(:with_api_key)

    expect do
      described_class.perform_now(conversation.id)
    end.not_to change(Note, :count)
  end
end
