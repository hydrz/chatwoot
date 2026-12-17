class CaptainListener < BaseListener
  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    assistant = resolution_assistant(conversation)
    return unless assistant

    enqueue_resolution_jobs(conversation, assistant)
  end

  private

  def resolution_assistant(conversation)
    inbox = conversation&.inbox
    return unless inbox&.captain_active?

    inbox.captain_assistant
  end

  def enqueue_resolution_jobs(conversation, assistant)
    Captain::ConversationFaqJob.perform_later(conversation.id) if assistant.feature_faq
    Captain::ContactMemoryJob.perform_later(conversation.id) if assistant.feature_memory
    Captain::ContactAttributesJob.perform_later(conversation.id) if assistant.feature_contact_attributes
  end
end
