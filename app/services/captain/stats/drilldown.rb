class Captain::Stats::Drilldown
  PER_PAGE = 25
  DURABLE_DAYS = 7

  def initialize(rows:, all_by_conversation:, period:)
    @rows = rows
    @all_by_conversation = all_by_conversation
    @period = period
  end

  def to_h
    selected = selected_rows
    page_rows = selected.slice((@period.current_page - 1) * PER_PAGE, PER_PAGE) || []
    index = conversation_index(page_rows)
    { payload: page_rows.map { |row| record_payload(row, index) }, meta: meta_payload(selected) }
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

  def selected_rows
    rows_for_metric.sort_by { |row| [-row.started_at.to_f, -row.id] }
  end

  def rows_for_metric
    primary_rows || secondary_rows || handled
  end

  def primary_rows
    case @period.metric
    when 'auto_resolution_rate' then resolved
    when 'handoff_rate' then handed_off
    when 'handoff_reason' then filter_handoff_reason(handed_off)
    when 'reopen_rate' then resolved.select { |row| row.reopened?(@all_by_conversation) }
    when 'durable_resolution_rate' then durable_rows(resolved)
    end
  end

  def secondary_rows
    case @period.metric
    when 'closed_with_team' then handled - resolved - handed_off
    when 'reopened_within_7_days' then resolved.select { |row| row.reopened_within?(@all_by_conversation, DURABLE_DAYS) }
    when 'stayed_closed' then resolved.reject { |row| row.reopened_within?(@all_by_conversation, DURABLE_DAYS) }
    end
  end

  def filter_handoff_reason(rows)
    return rows if @period.reason.blank?

    rows.select { |row| reason_category(row) == @period.reason }
  end

  def reason_category(row)
    category = row.handoff_reason_category.to_s
    ConversationOutcome::HANDOFF_REASON_CATEGORIES.include?(category) ? category : 'unclassified'
  end

  def durable_rows(rows)
    eligible = rows.select { |row| row.started_at <= DURABLE_DAYS.days.ago }
    eligible.reject { |row| row.reopened_within?(@all_by_conversation, DURABLE_DAYS) }
  end

  def conversation_index(rows)
    ids = rows.map(&:conversation_id).uniq
    conversations = Conversation.where(id: ids).includes(:contact, :inbox, :assignee).index_by(&:id)
    last_messages = Message.where(conversation_id: ids).order(:created_at, :id)
                           .group_by(&:conversation_id).transform_values(&:last)
    [conversations, last_messages]
  end

  def record_payload(row, index)
    conversations, last_messages = index
    {
      episode_id: row.id,
      episode_started_at: row.started_at.to_i,
      occurred_at: row.started_at.to_i,
      record_type: 'conversation',
      conversation_id: row.conversation_id,
      metric_value: row.resolution_seconds&.to_i,
      conversation: conversation_payload(conversations[row.conversation_id], last_messages[row.conversation_id]),
      handoff_reason_category: row.handoff_reason_category,
      resolved_at: row.resolved_at&.to_i,
      handoff_at: row.handoff_at&.to_i,
      captain_reply_count: row.captain_reply_count.to_i
    }
  end

  def conversation_payload(conversation, last_message)
    Captain::Stats::ConversationPayload.new(conversation: conversation, last_message: last_message).to_h
  end

  def meta_payload(selected)
    {
      current_page: @period.current_page,
      total_count: selected.size,
      conversation_count: selected.map(&:conversation_id).uniq.size
    }
  end
end
