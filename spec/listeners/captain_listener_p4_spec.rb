require 'rails_helper'

RSpec.describe CaptainListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:assistant) do
    create(:captain_assistant, account: account, config: {
             'feature_faq' => false,
             'feature_memory' => true,
             'feature_contact_attributes' => true
           })
  end
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :resolved) }
  let(:event) { Events::Base.new(Events::Types::CONVERSATION_RESOLVED, Time.zone.now, conversation: conversation) }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
  end

  it 'enqueues memory and contact attribute jobs independently from the FAQ job' do
    expect do
      listener.conversation_resolved(event)
    end.to have_enqueued_job(Captain::ContactMemoryJob).with(conversation.id)
    expect(Captain::ContactAttributesJob).to have_been_enqueued.with(conversation.id)
    expect(Captain::ConversationFaqJob).not_to have_been_enqueued
  end

  it 'does not enqueue either job when the flags are disabled' do
    assistant.update!(config: assistant.config.merge(
      'feature_memory' => false,
      'feature_contact_attributes' => false
    ))

    expect do
      listener.conversation_resolved(event)
    end.not_to have_enqueued_job(Captain::ContactMemoryJob)
    expect(Captain::ContactAttributesJob).not_to have_been_enqueued
  end
end
