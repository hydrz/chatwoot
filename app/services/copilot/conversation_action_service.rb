class Copilot::ConversationActionService
  class Error < StandardError; end

  HANDLERS = {
    'resolve_conversation' => :resolve_conversation,
    'add_label' => :add_label,
    'remove_label' => :remove_label,
    'assign_agent' => :assign_agent,
    'assign_team' => :assign_team,
    'set_priority' => :set_priority,
    'add_private_note' => :add_private_note
  }.freeze

  def initialize(action:, params:, conversation:, user:)
    @action = action.to_s
    @params = (params || {}).to_h.stringify_keys
    @conversation = conversation
    @user = user
  end

  def perform
    handler = HANDLERS[@action]
    raise Error, "Unsupported action: #{@action}" unless handler

    send(handler)
  end

  private

  def resolve_conversation
    ActionService.new(@conversation).resolve_conversation([])
  end

  def add_label
    ActionService.new(@conversation).add_label(labels)
  end

  def remove_label
    ActionService.new(@conversation).remove_label(labels)
  end

  def assign_agent
    agent_id = @params['agent_id'] || @params['assignee_id'] || @params['user_id']
    raise Error, 'Missing agent_id' if agent_id.blank?

    Conversations::AssignmentService.new(conversation: @conversation, assignee_id: agent_id).perform
  end

  def assign_team
    ActionService.new(@conversation).assign_team([@params['team_id'].to_i])
  end

  def set_priority
    ActionService.new(@conversation).change_priority([@params['priority'].presence || 'nil'])
  end

  def add_private_note
    content = @params['content'].to_s
    raise Error, 'Missing note content' if content.blank?

    Messages::MessageBuilder.new(@user, @conversation, { content: content, private: true, message_type: 'outgoing' }).perform
  end

  def labels
    raw = @params['labels'] || @params['label'] || @params['title']
    Array(raw).map(&:to_s).compact_blank
  end
end
