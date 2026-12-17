class Copilot::StopService
  def initialize(thread:)
    @thread = thread
  end

  def perform
    @thread.runs.active.find_each do |run|
      run.update!(status: 'stopped')
      mark_stopped(run.message || latest_message(:assistant))
      mark_stopped(user_message_for(run) || latest_message(:user))
    end
  end

  private

  def user_message_for(run)
    user_message_id = (run.context || {})['user_message_id']
    @thread.messages.find_by(id: user_message_id) if user_message_id.present?
  end

  def latest_message(message_type)
    @thread.messages.where(message_type: message_type).order(:id).last
  end

  def mark_stopped(message)
    return if message.blank? || message.message.to_h['status'] == 'stopped'

    message.update!(message: message.message.to_h.merge('status' => 'stopped'))
  end
end
