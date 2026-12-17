class Captain::AgentSession < ApplicationRecord
  self.table_name = 'agent_sessions'

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant'
  belongs_to :user, optional: true
  belongs_to :subject, polymorphic: true
  belongs_to :result, polymorphic: true, optional: true

  enum :session_type, { assistant: 0, copilot: 1 }

  validates :session_type, presence: true

  def final_action
    entries = Array(run_context)
    entry = entries.reverse.find { |item| item.is_a?(Hash) && item.key?('final_action') }
    entry&.[]('final_action')
  end

  def source
    entries = Array(run_context)
    entry = entries.reverse.find { |item| item.is_a?(Hash) && item.key?('source') }
    entry&.[]('source') || 'conversation'
  end
end
