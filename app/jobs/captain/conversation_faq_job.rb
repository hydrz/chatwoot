class Captain::ConversationFaqJob < ApplicationJob
  queue_as :default

  LOCK_TIMEOUT = 10.minutes

  def perform(conversation_id)
    conversation = Conversation.find_by(id: conversation_id)
    return unless conversation

    inbox = conversation.inbox
    return unless inbox&.captain_active?

    assistant = inbox.captain_assistant
    return unless assistant

    # The official design locks per assistant_id + language. The response language is
    # only known after generation, so this job holds one assistant-wide lock instead.
    lock_key = format(Redis::Alfred::CAPTAIN_CONVERSATION_FAQ_ASSISTANT_MUTEX, assistant_id: assistant.id)
    Redis::LockManager.new.with_lock(lock_key, LOCK_TIMEOUT) do
      stats = Captain::Assistant::ConversationFaqService.new(conversation: conversation).perform
      Rails.logger.info("[CAPTAIN][ConversationFaqJob] conversation=#{conversation.id} " \
                        "assistant=#{assistant.id} stats=#{stats.inspect}")
    end
  end
end
