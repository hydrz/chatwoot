class Captain::ContactAttributesJob < ApplicationJob
  queue_as :default

  def perform(conversation_id)
    conversation = Conversation.find_by(id: conversation_id)
    return unless conversation

    inbox = conversation.inbox
    return unless inbox&.captain_active?

    assistant = inbox.captain_assistant
    return unless assistant&.feature_contact_attributes

    Captain::ContactAttributesService.new(conversation: conversation).perform
  end
end
