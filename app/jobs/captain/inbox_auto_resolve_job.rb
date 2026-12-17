class Captain::InboxAutoResolveJob < ApplicationJob
  queue_as :default

  def perform(inbox)
    inbox = resolve_inbox(inbox)
    return unless inbox&.captain_active?

    assistant = inbox.captain_assistant
    return unless assistant
    return if assistant.auto_resolve_mode.to_s == 'disabled'

    stale_conversations(inbox, assistant).each do |conversation|
      process_conversation(conversation, assistant)
    end
  end

  private

  def resolve_inbox(inbox)
    return inbox if inbox.is_a?(Inbox)

    Inbox.find_by(id: inbox)
  end

  def stale_conversations(inbox, assistant)
    threshold = assistant.auto_resolve_after.minutes.ago
    inbox.conversations.pending
         .where(Conversation.arel_table[:last_activity_at].lt(threshold))
         .order(:id)
         .limit(Limits::BULK_ACTIONS_LIMIT)
  end

  def process_conversation(conversation, assistant)
    case assistant.auto_resolve_mode.to_s
    when 'legacy'
      resolve_conversation(conversation, assistant)
    when 'evaluated'
      evaluate_and_process(conversation, assistant)
    end
  end

  def evaluate_and_process(conversation, assistant)
    marker = activity_marker(conversation)
    outcome = Captain::ConversationCompletionService.new(conversation: conversation).perform
    conversation.reload
    return unless conversation.pending?
    return unless activity_marker(conversation) == marker

    case outcome.to_s
    when 'resolve'
      resolve_conversation(conversation, assistant)
    when 'waiting'
      resolve_waiting_conversation(conversation, assistant)
    when 'handoff'
      Captain::Tools::HandoffTool.new(assistant, conversation: conversation)
                                 .execute(reason: 'Inactive conversation needs human follow-up')
    end
  end

  def activity_marker(conversation)
    [conversation.last_activity_at, conversation.messages.maximum(:id)]
  end

  def resolve_conversation(conversation, assistant)
    send_resolution_message(conversation, assistant)
    conversation.resolved!
    record_resolution(conversation, assistant)
  end

  def resolve_waiting_conversation(conversation, assistant)
    send_resolution_message(conversation, assistant)
    conversation.resolved!
    conversation.update!(
      additional_attributes: (conversation.additional_attributes || {}).merge('waiting_on_customer' => true)
    )
    record_waiting(conversation, assistant)
  end

  def send_resolution_message(conversation, assistant)
    return unless assistant.send_inactivity_resolution_message
    return if assistant.resolution_message.blank?

    conversation.messages.create!(
      message_type: :outgoing,
      private: false,
      sender: assistant,
      account: conversation.account,
      inbox: conversation.inbox,
      content: assistant.resolution_message
    )
  end

  def record_resolution(conversation, assistant)
    Captain::ConversationOutcomeRecorder.new(assistant: assistant, conversation: conversation).record_resolution!
  rescue StandardError => e
    Rails.logger.error("Failed to record Captain auto resolution outcome: #{e.message}")
  end

  def record_waiting(conversation, assistant)
    Captain::ConversationOutcomeRecorder.new(assistant: assistant, conversation: conversation).record_waiting!
  rescue StandardError => e
    Rails.logger.error("Failed to record Captain auto waiting outcome: #{e.message}")
  end
end
