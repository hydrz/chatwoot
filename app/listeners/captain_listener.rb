class CaptainListener < BaseListener
  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    inbox = conversation&.inbox
    return unless inbox&.captain_active?

    assistant = inbox.captain_assistant
    return unless assistant

    Captain::ConversationFaqJob.perform_later(conversation.id) if assistant.feature_faq
    Captain::ContactMemoryJob.perform_later(conversation.id) if assistant.feature_memory
    Captain::ContactAttributesJob.perform_later(conversation.id) if assistant.feature_contact_attributes
  end
end
