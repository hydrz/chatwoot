require 'rails_helper'

RSpec.describe MessageTemplates::HookExecutionService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }

  it 'schedules a captain response for incoming messages when the inbox has an active captain assistant' do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    message = create(:message, conversation: conversation, inbox: inbox, account: account, message_type: :incoming)
    scheduler = instance_double(Captain::Conversation::ResponseSchedulerService, perform: true)
    allow(Captain::Conversation::ResponseSchedulerService).to receive(:new).with(message: message).and_return(scheduler)

    described_class.new(message: message).perform

    expect(scheduler).to have_received(:perform)
  end

  it 'does not schedule a captain response without an active captain assistant' do
    message = create(:message, conversation: conversation, inbox: inbox, account: account, message_type: :incoming)

    expect(Captain::Conversation::ResponseSchedulerService).not_to receive(:new)

    described_class.new(message: message).perform
  end
end
