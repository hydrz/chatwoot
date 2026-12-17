class Captain::Conversation::ResponseBuilderJob < ApplicationJob
  queue_as :default

  def perform(conversation, assistant, responding_to_message_id = nil)
    return unless conversation.pending?
    return if newer_customer_message_arrived?(conversation, responding_to_message_id)

    @conversation = conversation
    @assistant = assistant
    return unless @assistant.engages?(@conversation)

    Current.executed_by = assistant
    content = generate_response(responding_to_message_id)
    create_reply(content) if content.present?
  ensure
    Current.executed_by = nil
  end

  private

  def generate_response(responding_to_message_id)
    runner = Captain::Assistant::AgentRunnerService.new(assistant: @assistant, conversation: @conversation)
    history = Captain::Conversation::MessageHistoryBuilderService.new(conversation: @conversation).perform
    result = runner.generate_response(message_history: history)
    return if newer_customer_message_arrived?(@conversation, responding_to_message_id)
    return unless @conversation.reload.pending?

    result.to_s
  end

  def create_reply(content)
    first_reply = first_captain_public_reply?
    reply = nil
    ActiveRecord::Base.transaction do
      send_welcome_message if @assistant.welcome_message.present? && first_reply
      reply = @conversation.messages.create!(
        message_type: :outgoing,
        private: false,
        sender: @assistant,
        account: @conversation.account,
        inbox: @conversation.inbox,
        content: content
      )
      @conversation.account.increment_captain_response_usage
      record_reply_outcome
    end
    link_agent_session(reply)
  end

  # The official welcome-message send point could not be located. This fork's
  # explicit interpretation is to send welcome_message immediately before the
  # assistant's first public reply in the conversation.
  def send_welcome_message
    @conversation.messages.create!(
      message_type: :outgoing,
      private: false,
      sender: @assistant,
      account: @conversation.account,
      inbox: @conversation.inbox,
      content: @assistant.welcome_message
    )
  end

  def first_captain_public_reply?
    !@conversation.messages.where(sender: @assistant, message_type: :outgoing, private: false).exists?
  end

  def record_reply_outcome
    Captain::ConversationOutcomeRecorder.new(assistant: @assistant, conversation: @conversation).record_reply!
  rescue StandardError => e
    Rails.logger.error("Failed to record Captain reply outcome: #{e.message}")
  end

  def link_agent_session(reply)
    session = Captain::AgentSession.where(
      account_id: @conversation.account_id,
      assistant_id: @assistant.id,
      subject_type: 'Conversation',
      subject_id: @conversation.id,
      result_id: nil
    ).order(updated_at: :desc).first
    session&.update!(result: reply)
  rescue StandardError => e
    Rails.logger.error("Failed to link Captain agent session: #{e.message}")
  end

  def newer_customer_message_arrived?(conversation, responding_to_message_id)
    return false if responding_to_message_id.blank?

    conversation.messages.incoming.where(Message.arel_table[:id].gt(responding_to_message_id)).exists?
  end
end
