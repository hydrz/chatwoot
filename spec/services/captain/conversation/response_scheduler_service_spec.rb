require 'rails_helper'

RSpec.describe Captain::Conversation::ResponseSchedulerService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }

  before { create(:captain_inbox, captain_assistant: assistant, inbox: inbox) }

  it 'schedules the response builder job after the merge delay' do
    message = create(:message, conversation: conversation, inbox: inbox, account: account, message_type: :incoming)

    expect do
      described_class.new(message: message).perform
    end.to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)
      .with(conversation, assistant, message.id)
  end

  it 'does not schedule a response for outgoing messages' do
    message = create(:message, conversation: conversation, inbox: inbox, account: account, message_type: :outgoing)

    expect do
      described_class.new(message: message).perform
    end.not_to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)
  end

  it 'does not schedule a response when the inbox has no captain assistant' do
    unbound_inbox = create(:inbox, account: account)
    unbound_conversation = create(:conversation, account: account, inbox: unbound_inbox, status: :pending)
    message = create(:message, conversation: unbound_conversation, inbox: unbound_inbox,
                               account: account, message_type: :incoming)

    expect do
      described_class.new(message: message).perform
    end.not_to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)
  end
end
