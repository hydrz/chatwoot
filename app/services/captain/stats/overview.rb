class Captain::Stats::Overview
  def initialize(current:, previous:, tracking_started_at:, assistant_created_at:)
    @current = current
    @previous = previous
    @tracking_started_at = tracking_started_at || assistant_created_at
  end

  def to_h
    { tracking_started_at: @tracking_started_at&.iso8601 }
      .merge(volume_metrics)
      .merge(rate_metrics)
      .merge(extra_metrics)
  end

  private

  def volume_metrics
    {
      conversations_handled: count_metric(:handled_count),
      hours_saved: difference_metric(:hours_saved),
      autonomous_resolutions: raw_count_metric(:resolved_count),
      handoff_count: raw_count_metric(:handoff_count)
    }
  end

  def rate_metrics
    {
      auto_resolution_rate: rate_metric(:auto_resolution_rate),
      handoff_rate: rate_metric(:handoff_rate),
      conversation_depth: difference_metric(:conversation_depth),
      reopen_rate: rate_metric(:reopen_rate)
    }
  end

  def extra_metrics
    {
      median_resolution_seconds: difference_metric(:median_resolution_seconds),
      durable_resolution_rate: rate_metric(:durable_resolution_rate),
      autonomous_csat_score: csat_metric(:autonomous_csat_score),
      assisted_csat_score: csat_metric(:assisted_csat_score),
      human_only_csat_score: csat_metric(:human_only_csat_score)
    }
  end

  def count_metric(key)
    current = @current[key]
    previous = @previous[key]
    trend = previous.to_i.zero? ? nil : ((current - previous).to_f / previous * 100).round(1)
    { current: current, trend: trend }
  end

  def raw_count_metric(key)
    { current: @current[key], trend: @current[key] - @previous[key].to_i }
  end

  def rate_metric(key)
    difference_with_rounding(key, 1)
  end

  def csat_metric(key)
    difference_with_rounding(key, 2)
  end

  def difference_metric(key)
    difference_with_rounding(key, 2)
  end

  def difference_with_rounding(key, digits)
    current = @current[key]
    previous = @previous[key]
    trend = current.nil? || previous.nil? ? nil : (current - previous).round(digits)
    { current: current, trend: trend }
  end
end
