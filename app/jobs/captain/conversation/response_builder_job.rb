class Captain::Conversation::ResponseBuilderJob < ApplicationJob
  queue_as :default

  def perform(conversation, assistant, responding_to_message_id = nil)
    return unless conversation.pending?
    return if newer_customer_message_arrived?(conversation, responding_to_message_id)

    @conversation = conversation
    @assistant = assistant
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
    ActiveRecord::Base.transaction do
      @conversation.messages.create!(
        message_type: :outgoing,
        private: false,
        sender: @assistant,
        account: @conversation.account,
        inbox: @conversation.inbox,
        content: content
      )
      @conversation.account.increment_captain_response_usage
    end
  end

  def newer_customer_message_arrived?(conversation, responding_to_message_id)
    return false if responding_to_message_id.blank?

    conversation.messages.incoming.where(Message.arel_table[:id].gt(responding_to_message_id)).exists?
  end
end
