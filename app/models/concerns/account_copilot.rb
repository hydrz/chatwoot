module AccountCopilot
  extend ActiveSupport::Concern

  CAPTAIN_COPILOT_USAGE_KEY = 'captain_copilot_usage'.freeze

  included do
    has_many :copilot_threads, class_name: 'CopilotThread', dependent: :destroy_async
    has_many :copilot_messages, class_name: 'CopilotMessage', dependent: :destroy_async
    has_many :copilot_runs, class_name: 'CopilotRun', dependent: :destroy_async
  end

  # Fork-local Copilot usage counter: custom_attributes[captain_copilot_usage][YYYY-MM].
  def captain_copilot_usage(period = Time.current.strftime('%Y-%m'))
    usage = (custom_attributes || {})[CAPTAIN_COPILOT_USAGE_KEY]
    return 0 unless usage.is_a?(Hash)

    usage[period].to_i
  end

  def increment_captain_copilot_usage!(period = Time.current.strftime('%Y-%m'))
    with_lock do
      attributes = custom_attributes || {}
      usage = attributes[CAPTAIN_COPILOT_USAGE_KEY].is_a?(Hash) ? attributes[CAPTAIN_COPILOT_USAGE_KEY].dup : {}
      usage[period] = usage[period].to_i + 1
      update!(custom_attributes: attributes.merge(CAPTAIN_COPILOT_USAGE_KEY => usage))
    end
  end
end
