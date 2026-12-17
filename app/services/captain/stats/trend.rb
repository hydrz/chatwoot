class Captain::Stats::Trend
  def initialize(rows:, previous_rows:, period:)
    @rows = rows
    @previous_rows = previous_rows
    @period = period
  end

  def to_h
    { buckets: @period.trend_dates.map { |date| bucket_for(date) } }
  end

  private

  def current_buckets
    @current_buckets ||= bucket_counts(@rows)
  end

  def previous_buckets
    @previous_buckets ||= bucket_counts(@previous_rows)
  end

  def bucket_for(date)
    current = current_buckets[date]
    previous_date = date - @period.trend_dates.size
    previous = previous_buckets[previous_date]
    {
      starts_on: date.iso8601,
      ends_on: date.iso8601,
      conversations_handled: current[:handled],
      resolved_by_captain: current[:resolved],
      current_resolution_rate: resolution_rate(current),
      previous_starts_on: previous_date.iso8601,
      previous_ends_on: previous_date.iso8601,
      previous_resolution_rate: resolution_rate(previous)
    }
  end

  def resolution_rate(bucket)
    return nil unless bucket[:handled].positive?

    (bucket[:resolved].to_f / bucket[:handled] * 100).round(1)
  end

  def bucket_counts(rows)
    buckets = Hash.new { |hash, key| hash[key] = { handled: 0, resolved: 0 } }
    rows.each do |row|
      next unless row.handled?

      date = (row.started_at + @period.offset_seconds).to_date
      buckets[date][:handled] += 1
      buckets[date][:resolved] += 1 if row.resolved_by_captain?
    end
    buckets
  end
end
