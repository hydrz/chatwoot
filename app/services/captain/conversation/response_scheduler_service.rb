class Captain::Conversation::ResponseSchedulerService
  DEBOUNCE_DELAY = 5.seconds

  def initialize(message:)
    @message = message
    @conversation = message.conversation
    @assistant = message.inbox.captain_assistant
  end

  def perform
    return unless @message.incoming?
    return if @assistant.blank?
    return unless @assistant.engages?(@conversation)

    Captain::Conversation::ResponseBuilderJob
      .set(wait: DEBOUNCE_DELAY)
      .perform_later(@conversation, @assistant, @message.id)
  end
end
