require 'rails_helper'

RSpec.describe Captain::Conversation::ResponseSchedulerService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }

  before { create(:captain_inbox, captain_assistant: assistant, inbox: inbox) }

  def create_incoming_message
    create(:message, conversation: conversation, inbox: inbox, account: account, message_type: :incoming)
  end

  it 'does not schedule the assistant when the audience does not match' do
    assistant.update!(config: assistant.config.merge(
      'audience' => {
        'combinator' => 'all',
        'conditions' => [
          { 'source' => 'contact', 'attribute_key' => 'city', 'operator' => 'equal_to', 'values' => ['上海'] }
        ]
      }
    ))
    conversation.contact.update!(custom_attributes: { 'city' => '北京' })
    message = create_incoming_message

    expect do
      described_class.new(message: message).perform
    end.not_to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)
  end

  it 'schedules the assistant when the audience matches' do
    assistant.update!(config: assistant.config.merge(
      'audience' => {
        'combinator' => 'all',
        'conditions' => [
          { 'source' => 'contact', 'attribute_key' => 'city', 'operator' => 'equal_to', 'values' => ['上海'] }
        ]
      }
    ))
    conversation.contact.update!(custom_attributes: { 'city' => '上海' })
    message = create_incoming_message

    expect do
      described_class.new(message: message).perform
    end.to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)
  end

  it 'does not schedule the assistant outside business hours' do
    inbox.update!(working_hours_enabled: true)
    assistant.update!(config: assistant.config.merge('response_window' => 'business_hours'))

    travel_to(Time.zone.local(2026, 12, 13, 12, 0, 0)) do
      message = create_incoming_message

      expect do
        described_class.new(message: message).perform
      end.not_to have_enqueued_job(Captain::Conversation::ResponseBuilderJob)
    end
  end
end
