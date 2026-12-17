class Captain::Tools::PlaygroundHandoffTool < RubyLLM::Tool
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

  def initialize(assistant, tracker: nil)
    @assistant = assistant
    @tracker = tracker
    super()
  end

  def name
    'handoff'
  end

  def execute(reason: nil, reason_category: DEFAULT_REASON_CATEGORY)
    category = normalize_reason_category(reason_category)
    @tracker&.record_tool_call(name, { 'reason' => reason, 'reason_category' => category })
    @tracker&.record_handoff(reason_category: category)
    @tracker&.record_handoff_action(from_title: @assistant.name, to_title: 'Human agent',
                                    reason: reason.presence || category)
    message = "Playground handoff recorded (#{category})"
    @tracker&.record_tool_result(name, message)
    message
  end

  private

  def normalize_reason_category(reason_category)
    category = reason_category.to_s
    REASON_CATEGORIES.include?(category) ? category : DEFAULT_REASON_CATEGORY
  end
end
