class Captain::AssistantStatsService
  def initialize(assistant:, params: {})
    @assistant = assistant
    @period = Captain::Stats::Period.new(params)
    @repository = Captain::Stats::Repository.new(assistant: assistant)
  end

  def overview
    current_rows = period_rows(@period.since, @period.until)
    previous_since, previous_until = @period.previous_period
    previous_rows = period_rows(previous_since, previous_until)
    Captain::Stats::Overview.new(
      current: metrics_for(current_rows),
      previous: metrics_for(previous_rows),
      tracking_started_at: @repository.tracking_started_at,
      assistant_created_at: @assistant.created_at
    ).to_h
  end

  def overview_summary
    result = Captain::OverviewSummaryService.new(
      account: @assistant.account,
      assistant: @assistant,
      first_name: summary_first_name,
      stats: overview,
      period: @period.summary_period
    ).perform
    message = result.is_a?(Hash) ? result[:message].to_s : ''
    { points: message.present? ? [message] : [] }
  end

  def period_summary
    @period.summary_period
  end

  def resolution_flow
    rows = period_rows(@period.since, @period.until)
    Captain::Stats::ResolutionFlow.new(rows: rows, all_by_conversation: all_by_conversation(rows)).to_h
  end

  def resolution_trend
    rows = period_rows(@period.since, @period.until)
    previous_since, previous_until = @period.previous_period
    previous_rows = period_rows(previous_since, previous_until)
    Captain::Stats::Trend.new(rows: rows, previous_rows: previous_rows, period: @period).to_h
  end

  def drilldown
    rows = period_rows(@period.since, @period.until)
    Captain::Stats::Drilldown.new(
      rows: rows,
      all_by_conversation: all_by_conversation(rows),
      period: @period
    ).to_h
  end

  private

  def period_rows(since_time, until_time)
    @repository.period_rows(since_time, until_time)
  end

  def all_by_conversation(rows)
    @repository.all_by_conversation(rows)
  end

  def metrics_for(rows)
    Captain::Stats::Metrics.new(rows: rows, all_by_conversation: all_by_conversation(rows)).to_h
  end

  def summary_first_name
    name = Current.user&.available_name.presence || Current.user&.name.to_s
    name.to_s.split(' ').first.presence || 'there'
  end
end
