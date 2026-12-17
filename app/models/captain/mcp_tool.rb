class Captain::McpTool < ApplicationRecord
  self.table_name = 'captain_mcp_tools'

  PARAM_SOURCES = %w[model verified.email fixed].freeze

  belongs_to :account
  belongs_to :mcp_server, class_name: 'Captain::McpServer'
  has_many :mcp_tool_calls, class_name: 'Captain::McpToolCall', foreign_key: :mcp_tool_id, dependent: :nullify

  validates :name, :captain_name, :approved_digest, presence: true
  validates :captain_name, uniqueness: true
  validates :name, uniqueness: { scope: :mcp_server_id }

  before_validation :assign_account
  before_validation :assign_captain_name

  scope :enabled, -> { where(enabled: true) }

  def runtime_ready?
    enabled? && approved?
  end

  def approved?
    review_state == 'current'
  end

  def requires_verified_customer?
    settings.to_h['requires_email_verification'] == true ||
      param_sources.to_h.values.any? { |entry| entry.is_a?(Hash) && entry['source'] == 'verified.email' }
  end

  def self.captain_name_for(server_id, tool_name)
    suffix = tool_name.to_s.gsub(/[^a-zA-Z0-9_-]/, '_').gsub(/_+/, '_').delete_prefix('_').delete_suffix('_')
    suffix = 'tool' if suffix.blank?
    "mcp_#{server_id}_#{suffix}".truncate(64, omission: '')
  end

  private

  def assign_account
    self.account ||= mcp_server&.account
  end

  def assign_captain_name
    return if captain_name.present? || mcp_server_id.blank? || name.blank?

    self.captain_name = self.class.captain_name_for(mcp_server_id, name)
  end
end
