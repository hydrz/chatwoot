require 'rails_helper'

RSpec.describe Captain::ConversationFaqJob do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'feature_faq' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :resolved) }
  let(:lock_manager) { instance_double(Redis::LockManager) }
  let(:service) { instance_double(Captain::Assistant::ConversationFaqService, perform: { created: 1, attached: 0, discarded: 0 }) }
  let(:lock_key) { format(Redis::Alfred::CAPTAIN_CONVERSATION_FAQ_ASSISTANT_MUTEX, assistant_id: assistant.id) }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    allow(Redis::LockManager).to receive(:new).and_return(lock_manager)
    allow(lock_manager).to receive(:with_lock).with(lock_key, described_class::LOCK_TIMEOUT).and_yield.and_return(true)
    allow(Captain::Assistant::ConversationFaqService).to receive(:new).with(conversation: conversation).and_return(service)
  end

  it 'runs the service under an assistant lock with a ten minute TTL' do
    expect(described_class::LOCK_TIMEOUT).to eq(10.minutes)

    described_class.perform_now(conversation.id)

    expect(lock_manager).to have_received(:with_lock).with(lock_key, 10.minutes)
    expect(service).to have_received(:perform)
  end

  it 'skips processing when the lock is already held' do
    allow(lock_manager).to receive(:with_lock).with(lock_key, described_class::LOCK_TIMEOUT).and_return(false)

    described_class.perform_now(conversation.id)

    expect(service).not_to have_received(:perform)
  end

  it 'skips processing when the conversation inbox is not bound to an assistant' do
    unbound_conversation = create(:conversation, account: account, inbox: create(:inbox, account: account), status: :resolved)

    described_class.perform_now(unbound_conversation.id)

    expect(Captain::Assistant::ConversationFaqService).not_to have_received(:new)
  end
end
