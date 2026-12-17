class Captain::McpToolCall < ApplicationRecord
  self.table_name = 'captain_mcp_tool_calls'

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant', optional: true
  belongs_to :mcp_server, class_name: 'Captain::McpServer'
  belongs_to :mcp_tool, class_name: 'Captain::McpTool', optional: true
  belongs_to :agent_session, class_name: 'Captain::AgentSession', optional: true
  belongs_to :conversation, class_name: '::Conversation', optional: true

  alias_attribute :tool_name, :name

  validates :name, presence: true
  validates :status, inclusion: { in: %w[completed failed] }

  scope :recent, -> { order(created_at: :desc, id: :desc) }
end
