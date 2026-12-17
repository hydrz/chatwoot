class Captain::EngagementService
  def initialize(assistant:, conversation:)
    @assistant = assistant
    @conversation = conversation
  end

  def engages?
    response_window_allows? && audience_allows?
  end

  private

  def response_window_allows?
    case @assistant.response_window
    when 'business_hours'
      inbox_working_now?
    when 'outside_business_hours'
      !inbox_working_now?
    else
      true
    end
  end

  def inbox_working_now?
    @conversation.inbox.working_now?
  end

  def audience_allows?
    return true if @assistant.audience.blank?

    Captain::AudienceMatcher.new(audience: @assistant.audience, conversation: @conversation).matches?
  end
end
