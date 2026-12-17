class Copilot::RunJob < ApplicationJob
  queue_as :default

  def perform(run)
    record = resolve_run(run)
    return if record.blank? || record.reload.stopped?

    Copilot::AgentRunnerService.new(run: record).perform
  rescue StandardError => e
    record_failure(record || run, e)
  end

  private

  def resolve_run(run)
    return run if run.is_a?(CopilotRun)

    CopilotRun.find_by(id: run)
  end

  def record_failure(run, error)
    return unless run.is_a?(CopilotRun)

    run.update!(status: 'failed', error: error.message)
    message = run.message
    message&.update!(message: message.message.to_h.merge('status' => 'failed'))
  rescue StandardError => e
    Rails.logger.error("Copilot run #{run.id} failed: #{e.message}")
  end
end
