class CaptainListener < BaseListener
  def conversation_resolved(event)
    conversation = extract_conversation_and_account(event)[0]
    inbox = conversation&.inbox
    return unless inbox&.captain_active?

    assistant = inbox.captain_assistant
    return unless assistant&.feature_faq

    Captain::ConversationFaqJob.perform_later(conversation.id)
  end
end
