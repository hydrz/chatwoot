class Captain::Assistant::SessionRecorder
  def initialize(assistant:, conversation:, model:, tracker:)
    @assistant = assistant
    @conversation = conversation
    @model = model
    @tracker = tracker
  end

  def perform
    return if @conversation.blank? || @assistant.blank? || @tracker.blank?

    Captain::AgentSession.create!(session_attributes)
  rescue StandardError => e
    Rails.logger.error("Failed to record Captain agent session: #{e.message}")
    nil
  end

  private

  def session_attributes
    {
      account: @assistant.account,
      assistant: @assistant,
      user: Current.user.is_a?(User) ? Current.user : nil,
      subject: @conversation,
      session_type: :assistant,
      llm_model: @model,
      faq_ids: @tracker.faq_ids.uniq,
      used_faq_ids: @tracker.faq_ids.uniq,
      document_ids: @tracker.document_ids.uniq,
      cited_document_ids: @tracker.cited_document_ids.uniq,
      scenario_ids: @tracker.scenario_ids.uniq,
      run_context: @tracker.run_context
    }
  end
end
