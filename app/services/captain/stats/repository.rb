class Captain::Stats::Repository
  OUTCOME_COLUMNS = %i[
    id conversation_id started_at resolved_at handoff_at handoff_reason_category
    first_human_reply_at first_captain_reply_at captain_reply_count csat_rating
    episode_trigger ended_at
  ].freeze

  def initialize(assistant:)
    @assistant = assistant
  end

  def period_rows(since_time, until_time)
    scope = base_scope.where(table[:started_at].gteq(since_time))
                      .where(table[:started_at].lteq(until_time))
    map_outcomes(scope.pluck(*OUTCOME_COLUMNS))
  end

  def all_by_conversation(rows)
    conversation_ids = rows.map(&:conversation_id).uniq
    return {} if conversation_ids.empty?

    map_outcomes(base_scope.where(conversation_id: conversation_ids).pluck(*OUTCOME_COLUMNS))
      .group_by(&:conversation_id)
  end

  def tracking_started_at
    base_scope.minimum(:started_at)
  end

  private

  def base_scope
    ConversationOutcome.where(account_id: @assistant.account_id, assistant_id: @assistant.id)
  end

  def table
    ConversationOutcome.arel_table
  end

  def map_outcomes(rows)
    rows.map { |values| Captain::Stats::Outcome.new(OUTCOME_COLUMNS.zip(values).to_h) }
  end
end
