class Captain::ConversationOutcomeRecorder
  def initialize(assistant:, conversation:)
    @assistant = assistant
    @conversation = conversation
    @current_outcome = nil
  end

  def record_reply!(at: Time.current)
    update_outcome do |outcome|
      outcome.captain_reply_count = outcome.captain_reply_count.to_i + 1
      outcome.first_captain_reply_at ||= at
      outcome.last_captain_reply_at = at
    end
  end

  def record_handoff!(reason_category: 'missing_knowledge', at: Time.current)
    category = normalize_reason_category(reason_category)
    update_outcome do |outcome|
      outcome.handoff_at = at
      outcome.handoff_reason_category = category
    end
  end

  def record_resolution!(at: Time.current)
    update_outcome { |outcome| outcome.resolved_at = at }
  end

  def record_waiting!(at: Time.current)
    update_outcome { |outcome| outcome.resolved_at = at }
  end

  private

  def update_outcome
    outcome = current_outcome
    yield outcome
    outcome.save!
    outcome
  rescue ActiveRecord::RecordNotUnique
    @current_outcome = nil
    retry
  end

  def current_outcome
    @current_outcome ||= open_outcome || build_outcome
  end

  def open_outcome
    ConversationOutcome.where(account_id: @conversation.account_id, conversation_id: @conversation.id)
                       .where(ended_at: nil)
                       .order(started_at: :desc, id: :desc)
                       .first
  end

  def build_outcome
    ConversationOutcome.new(
      account_id: @conversation.account_id,
      assistant_id: @assistant.id,
      conversation_id: @conversation.id,
      inbox_id: @conversation.inbox_id,
      started_at: Time.current,
      episode_trigger: initial_episode? ? 'initial' : 'reopen'
    )
  end

  def initial_episode?
    !ConversationOutcome.exists?(account_id: @conversation.account_id, conversation_id: @conversation.id)
  end

  def normalize_reason_category(reason_category)
    category = reason_category.to_s
    return category if ConversationOutcome::HANDOFF_REASON_CATEGORIES.include?(category)

    'missing_knowledge'
  end
end
