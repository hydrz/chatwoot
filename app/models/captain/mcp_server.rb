class Captain::McpServer < ApplicationRecord
  self.table_name = 'captain_mcp_servers'

  AUTH_TYPES = %w[none bearer api_key oauth2].freeze

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant'
  has_many :mcp_tools, class_name: 'Captain::McpTool', foreign_key: :mcp_server_id, dependent: :destroy
  has_many :mcp_tool_calls, class_name: 'Captain::McpToolCall', foreign_key: :mcp_server_id, dependent: :destroy

  validates :name, :url, presence: true
  validates :auth_type, inclusion: { in: AUTH_TYPES }
  validate :url_must_be_http
  validate :assistant_belongs_to_account

  scope :enabled, -> { where(enabled: true) }
  scope :active, -> { where(status: 'active') }

  def oauth2?
    auth_type == 'oauth2'
  end

  private

  def url_must_be_http
    return if url.blank?

    uri = URI.parse(url.to_s)
    return if %w[http https].include?(uri.scheme) && uri.host.present?

    errors.add(:url, :invalid)
  rescue URI::InvalidURIError
    errors.add(:url, :invalid)
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end
end
