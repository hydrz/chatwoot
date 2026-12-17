require 'rails_helper'

describe CaptainListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'feature_faq' => true }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :resolved) }
  let(:event) { Events::Base.new(Events::Types::CONVERSATION_RESOLVED, Time.zone.now, conversation: conversation) }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
  end

  describe '#conversation_resolved' do
    it 'enqueues the FAQ job when the assistant has feature_faq enabled' do
      expect do
        listener.conversation_resolved(event)
      end.to have_enqueued_job(Captain::ConversationFaqJob).with(conversation.id)
    end

    it 'does not enqueue when feature_faq is disabled' do
      assistant.update!(config: { 'feature_faq' => false })

      expect do
        listener.conversation_resolved(event)
      end.not_to have_enqueued_job(Captain::ConversationFaqJob)
    end

    it 'does not enqueue when the inbox has no captain assistant' do
      unbound_inbox = create(:inbox, account: account)
      unbound_conversation = create(:conversation, account: account, inbox: unbound_inbox, status: :resolved)
      unbound_event = Events::Base.new(Events::Types::CONVERSATION_RESOLVED, Time.zone.now, conversation: unbound_conversation)

      expect do
        listener.conversation_resolved(unbound_event)
      end.not_to have_enqueued_job(Captain::ConversationFaqJob)
    end
  end
end
