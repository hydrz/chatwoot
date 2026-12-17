class Captain::Tools::HandoffTool < RubyLLM::Tool
  REASON_CATEGORIES = ConversationOutcome::HANDOFF_REASON_CATEGORIES
  DEFAULT_REASON_CATEGORY = 'missing_knowledge'.freeze

  description 'Transfer the conversation to a human agent when the FAQ cannot answer'
  parameters type: 'object',
             required: [],
             properties: {
               reason: { type: 'string', description: 'Why the conversation needs a human agent' },
               reason_category: {
                 type: 'string',
                 enum: REASON_CATEGORIES,
                 description: 'Category describing why the conversation was handed off'
               }
             }

  def initialize(assistant, conversation:, tracker: nil)
    @assistant = assistant
    @conversation = conversation
    @tracker = tracker
    super()
  end

  def name
    'handoff'
  end

  def execute(reason: nil, reason_category: DEFAULT_REASON_CATEGORY)
    category = normalize_reason_category(reason_category)
    @tracker&.record_tool_call(name, { 'reason' => reason, 'reason_category' => category })
    # Callers may hand us a conversation object with unsaved in-memory
    # changes (e.g. a display_id assigned locally); with_lock cannot run
    # on a dirty record, so resync with the persisted state first.
    @conversation.reload if @conversation.changed?
    result = @conversation.with_lock do
      if @conversation.pending?
        perform_handoff(reason, category)
      else
        'Conversation has already been handed off'
      end
    end
    @tracker&.record_tool_result(name, result)
    result
  end

  private

  def perform_handoff(reason, category)
    send_handoff_message
    create_note(reason)
    @conversation.bot_handoff!
    record_handoff_outcome(category)
    @tracker&.record_handoff(reason_category: category)
    @tracker&.record_handoff_action(from_title: @assistant.name, to_title: 'Human agent', reason: reason.presence || category)
    'Conversation handed off to a human agent'
  end

  def normalize_reason_category(reason_category)
    category = reason_category.to_s
    REASON_CATEGORIES.include?(category) ? category : DEFAULT_REASON_CATEGORY
  end

  def send_handoff_message
    return if @assistant.handoff_message.blank?

    @conversation.messages.create!(
      message_type: :outgoing,
      private: false,
      sender: @assistant,
      account: @conversation.account,
      inbox: @conversation.inbox,
      content: @assistant.handoff_message
    )
  end

  def create_note(reason)
    content = ['AI handoff: conversation transferred to a human agent.', reason.presence].compact.join(' ')
    @conversation.messages.create!(
      message_type: :outgoing,
      private: true,
      sender: @assistant,
      account: @conversation.account,
      inbox: @conversation.inbox,
      content: content
    )
  end

  def record_handoff_outcome(category)
    Captain::ConversationOutcomeRecorder.new(assistant: @assistant, conversation: @conversation)
                                        .record_handoff!(reason_category: category)
  rescue StandardError => e
    Rails.logger.error("Failed to record Captain handoff outcome: #{e.message}")
  end
end
