class Captain::Scenario < ApplicationRecord
  self.table_name = 'captain_scenarios'

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant'

  validates :title, :instruction, presence: true
  validate :assistant_belongs_to_account
  validate :tools_must_be_strings

  before_validation :default_tools
  before_validation :ensure_account

  scope :enabled, -> { where(enabled: true) }
  scope :ordered, -> { order(created_at: :desc, id: :desc) }

  def agent_name
    slug = title.to_s.parameterize(separator: '_').truncate(40, omission: '').presence || 'scenario'
    "scenario_#{id || 'pending'}_#{slug}_agent"
  end

  def handoff_tool_name
    "handoff_to_#{agent_name}"
  end

  private

  def default_tools
    self.tools = [] if tools.nil?
  end

  def ensure_account
    self.account ||= assistant&.account
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end

  def tools_must_be_strings
    return if tools.is_a?(Array) && tools.all? { |tool| tool.is_a?(String) }

    errors.add(:tools, :invalid)
  end
end
