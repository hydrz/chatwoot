class Copilot::ContextBuilder
  def initialize(run:)
    @run = run
    @thread = run.copilot_thread
    @account = run.account
  end

  def conversation
    return @conversation if defined?(@conversation)

    conversation_id = context_value('conversation_id')
    @conversation = conversation_id.present? ? @account.conversations.find_by(id: conversation_id) : nil
  end

  def history
    conversation_history + thread_history
  end

  private

  def context_value(key)
    (@run.context || {}).with_indifferent_access[key]
  end

  def conversation_history
    return [] unless conversation

    Captain::Conversation::MessageHistoryBuilderService.new(conversation: conversation).perform
  end

  def thread_history
    scope = @thread.messages.where(message_type: [:user, :assistant]).order(:created_at, :id)
    scope.filter_map do |message|
      content = message.content.strip
      next if content.blank?

      { role: message.user? ? 'user' : 'assistant', content: content }
    end
  end
end
