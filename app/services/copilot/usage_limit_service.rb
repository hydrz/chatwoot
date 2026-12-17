class Copilot::UsageLimitService
  CONFIG_KEY = 'CAPTAIN_COPILOT_LIMITS'.freeze

  def initialize(account:, now: Time.current)
    @account = account
    @period = now.strftime('%Y-%m')
  end

  def exceeded?
    limit = monthly_limit
    return false if limit.nil?

    @account.captain_copilot_usage(@period) >= limit
  end

  def record_assistant_message!
    @account.increment_captain_copilot_usage!(@period)
  end

  private

  # Fork-local limit口径: InstallationConfig CAPTAIN_COPILOT_LIMITS maps
  # account_id (string) to a monthly cap on assistant messages. Missing accounts are unlimited.
  def monthly_limit
    limits = parsed_limits
    return nil unless limits.is_a?(Hash)

    value = limits[@account.id.to_s] || limits[@account.id] || limits[@account.id.to_s.to_sym]
    value.present? ? value.to_i : nil
  end

  def parsed_limits
    raw = InstallationConfig.find_by(name: CONFIG_KEY)&.value
    raw.is_a?(String) ? JSON.parse(raw) : raw
  rescue JSON::ParserError
    nil
  end
end
