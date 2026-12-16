class Captain::Conversation::MessageHistoryBuilderService
  DEFAULT_LIMIT = 20

  def initialize(conversation:, limit: DEFAULT_LIMIT)
    @conversation = conversation
    @limit = limit
  end

  def perform
    messages = recent_messages
    messages.filter_map do |message|
      content = message.content.to_s.strip
      next if content.blank?

      { role: message.incoming? ? 'user' : 'assistant', content: content }
    end
  end

  private

  def recent_messages
    @conversation.messages
                 .where(private: false, message_type: [:incoming, :outgoing])
                 .reorder(created_at: :desc, id: :desc)
                 .limit(@limit)
                 .to_a
                 .reverse
  end
end
