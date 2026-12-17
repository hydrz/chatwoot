class Captain::Stats::Metrics
  DURABLE_DAYS = 7
  SECONDS_SAVED_PER_REPLY = 120

  def initialize(rows:, all_by_conversation:)
    @rows = rows
    @all_by_conversation = all_by_conversation
  end

  def to_h
    counts_payload.merge(rates_payload).merge(activity_payload).merge(csat_payload)
  end

  private

  def handled
    @handled ||= @rows.select(&:handled?)
  end

  def resolved
    @resolved ||= handled.select(&:resolved_by_captain?)
  end

  def handed_off
    @handed_off ||= handled.select(&:handed_off?)
  end

  def reopened
    @reopened ||= resolved.select { |row| row.reopened?(@all_by_conversation) }
  end

  def eligible_durable
    @eligible_durable ||= resolved.select { |row| row.started_at <= DURABLE_DAYS.days.ago }
  end

  def durable_reopened
    eligible_durable.select { |row| row.reopened_within?(@all_by_conversation, DURABLE_DAYS) }
  end

  def replied
    @replied ||= handled.select { |row| row.captain_reply_count.to_i.positive? }
  end

  def replies
    @replies ||= @rows.sum { |row| row.captain_reply_count.to_i }
  end

  def counts_payload
    {
      handled_count: handled.size,
      resolved_count: resolved.size,
      handoff_count: handed_off.size,
      reopened_count: reopened.size,
      replies: replies,
      replied_count: replied.size
    }
  end

  def rates_payload
    {
      auto_resolution_rate: percentage(resolved.size, handled.size),
      handoff_rate: percentage(handed_off.size, handled.size),
      reopen_rate: percentage(reopened.size, resolved.size)
    }
  end

  def activity_payload
    {
      hours_saved: (replies * SECONDS_SAVED_PER_REPLY / 3600.0).round(2),
      conversation_depth: replied.empty? ? 0.0 : (replies.to_f / replied.size).round(2),
      median_resolution_seconds: median(handled.filter_map(&:resolution_seconds).sort),
      durable_resolution_rate: durable_rate
    }
  end

  def csat_payload
    {
      autonomous_csat_score: csat(handled.select(&:resolved_by_captain?)),
      assisted_csat_score: csat(handled.reject(&:resolved_by_captain?)),
      human_only_csat_score: csat(@rows.reject(&:handled?))
    }
  end

  def durable_rate
    return nil if eligible_durable.empty?

    percentage(eligible_durable.size - durable_reopened.size, eligible_durable.size)
  end

  def percentage(part, whole)
    return 0.0 if whole.to_i.zero?

    (part.to_f / whole * 100).round(1)
  end

  def median(values)
    return nil if values.empty?

    middle = values.size / 2
    result = values.size.odd? ? values[middle] : (values[middle - 1] + values[middle]) / 2.0
    result.round(1)
  end

  def csat(rows)
    ratings = rows.filter_map(&:csat_rating)
    return nil if ratings.empty?

    (ratings.sum.to_f / ratings.size).round(2)
  end
end
