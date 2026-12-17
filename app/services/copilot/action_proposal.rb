class Copilot::ActionProposal
  ACTIONS = %w[
    resolve_conversation add_label remove_label assign_agent assign_team set_priority add_private_note
  ].freeze
  SUMMARY_BY_ACTION = {
    'resolve_conversation' => 'SET_STATUS_RESOLVED',
    'add_label' => 'ADD_LABELS',
    'remove_label' => 'REMOVE_LABELS',
    'assign_agent' => 'ASSIGN_AGENT',
    'assign_team' => 'ASSIGN_TEAM',
    'add_private_note' => 'ADD_PRIVATE_NOTE'
  }.freeze
  SET_PRIORITY_SUMMARY = lambda do |priority|
    level = priority.to_s.upcase
    %w[LOW MEDIUM HIGH URGENT].include?(level) ? "SET_PRIORITY_#{level}" : 'SET_PRIORITY'
  end

  def initialize(action:, params:, content:, conversation:, account:)
    @action = action.to_s
    @params = (params || {}).to_h.stringify_keys
    @content = content.to_s
    @conversation = conversation
    @account = account
  end

  def valid?
    ACTIONS.include?(@action) && @conversation.present?
  end

  def to_h
    normalized = normalized_params
    {
      'status' => 'awaiting_approval',
      'action' => @action,
      'summary' => summary(normalized),
      'count' => 1,
      'values' => values(normalized),
      'targets' => [target],
      'params' => normalized,
      'content' => approval_content(normalized)
    }
  end

  private

  def normalized_params
    case @action
    when 'add_label', 'remove_label'
      { 'labels' => labels_param }
    when 'assign_agent'
      { 'agent_id' => first_present('agent_id', 'assignee_id', 'user_id', 'id') }
    when 'assign_team'
      { 'team_id' => first_present('team_id', 'id') }
    when 'set_priority'
      { 'priority' => first_present('priority', 'value', 'level').to_s }
    when 'add_private_note'
      { 'content' => note_content }
    else
      {}
    end
  end

  def labels_param
    raw = @params['labels'] || @params['label'] || @params['title'] || @params['name']
    Array(raw).map(&:to_s).compact_blank
  end

  def first_present(*keys)
    keys.each do |key|
      value = @params[key]
      return value if value.present?
    end
    nil
  end

  def note_content
    first_present('content', 'note', 'text', 'message') || @content
  end

  def summary(normalized)
    return SET_PRIORITY_SUMMARY.call(normalized['priority']) if @action == 'set_priority'

    SUMMARY_BY_ACTION.fetch(@action, @action.upcase)
  end

  def values(normalized)
    case @action
    when 'add_label', 'remove_label'
      { 'labels' => normalized['labels'] }
    when 'assign_agent'
      { 'agents' => agent_name(normalized['agent_id']) }
    when 'assign_team'
      { 'team' => team_name(normalized['team_id']) }
    else
      {}
    end
  end

  def agent_name(agent_id)
    @account.users.find_by(id: agent_id)&.available_name || agent_id.to_s
  end

  def team_name(team_id)
    @account.teams.find_by(id: team_id)&.name || team_id.to_s
  end

  def approval_content(normalized)
    @action == 'add_private_note' ? normalized['content'] : @content
  end

  def target
    {
      'label' => "##{@conversation.display_id}",
      'url' => "/app/accounts/#{@account.id}/conversations/#{@conversation.id}"
    }
  end
end
