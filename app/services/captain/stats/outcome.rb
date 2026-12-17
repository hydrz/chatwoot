class Captain::Stats::Outcome
  ATTRIBUTES = %i[
    id conversation_id started_at resolved_at handoff_at handoff_reason_category
    first_human_reply_at first_captain_reply_at captain_reply_count csat_rating
    episode_trigger ended_at
  ].freeze

  attr_reader(*ATTRIBUTES)

  def initialize(attributes)
    ATTRIBUTES.each { |attribute| instance_variable_set("@#{attribute}", attributes[attribute]) }
  end

  def handled?
    captain_reply_count.to_i.positive? || handoff_at.present? ||
      resolved_at.present? || first_captain_reply_at.present?
  end

  def resolved_by_captain?
    handled? && resolved_at.present? && handoff_at.blank? && first_human_reply_at.blank?
  end

  def handed_off?
    handled? && handoff_at.present?
  end

  def reopened?(all_by_conversation)
    later_reopen_rows(all_by_conversation).any?
  end

  def reopened_within?(all_by_conversation, days)
    cutoff = resolved_at + days.days
    later_reopen_rows(all_by_conversation).any? { |other| other.started_at <= cutoff }
  end

  def resolution_seconds
    return unless resolved_at.present?

    [resolved_at - started_at, 0].max.to_f
  end

  private

  def later_reopen_rows(all_by_conversation)
    return [] unless resolved_by_captain? && resolved_at.present?

    Array(all_by_conversation[conversation_id]).select do |other|
      next false if other.id == id || other.started_at <= started_at

      other.started_at >= resolved_at || other.episode_trigger.to_s == 'reopen'
    end
  end
end
