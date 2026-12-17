class Copilot::TurnService
  RUN_TYPE = 'Copilot::Runs::Chat'.freeze

  def initialize(thread:, account:, user:, message:, conversation_id: nil, assistant_id: nil, request_type: nil)
    @thread = thread
    @account = account
    @user = user
    @message = message.to_s
    @conversation_id = conversation_id
    @assistant_id = assistant_id
    @request_type = request_type
  end

  def perform
    result = nil
    ActiveRecord::Base.transaction do
      attach_assistant
      @thread.generate_title!(@message)
      user_message = create_user_message
      run = create_run(user_message)
      assistant_message = create_assistant_message(run)
      run.update!(message: assistant_message)
      Copilot::UsageLimitService.new(account: @account).record_assistant_message!
      result = { thread: @thread, user_message: user_message, assistant_message: assistant_message, run: run }
    end
    Copilot::RunJob.perform_later(result[:run])
    result
  end

  private

  def attach_assistant
    return if @thread.assistant.present? || @assistant_id.blank?

    @thread.assistant = @account.captain_assistants.find_by(id: @assistant_id)
    @thread.save! if @thread.changed?
  end

  def create_user_message
    @thread.messages.create!(
      account: @account,
      message_type: :user,
      message: { 'content' => @message, 'role' => 'user', 'status' => 'pending' }
    )
  end

  def create_run(user_message)
    @thread.runs.create!(
      account: @account,
      user: @user,
      type: RUN_TYPE,
      status: 'queued',
      context: build_context(user_message)
    )
  end

  def build_context(user_message)
    conversation = @conversation_id.present? ? @account.conversations.find_by(id: @conversation_id) : nil
    context = {
      'user_message_id' => user_message.id,
      'conversation_id' => conversation&.id,
      'request_type' => @request_type.presence
    }
    context.compact
  end

  def create_assistant_message(run)
    @thread.messages.create!(
      account: @account,
      message_type: :assistant,
      message: { 'content' => '', 'role' => 'assistant', 'status' => 'processing', 'run_id' => run.id }
    )
  end
end
