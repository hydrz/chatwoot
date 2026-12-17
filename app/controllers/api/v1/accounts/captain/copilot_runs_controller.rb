class Api::V1::Accounts::Captain::CopilotRunsController < Api::V1::Accounts::BaseController
  before_action :set_run, only: [:approve, :reject]

  def approve
    decide('approve')
  end

  def reject
    decide('reject')
  end

  private

  def set_run
    @run = Current.account.copilot_runs.find(params[:id])
  end

  def decide(decision)
    result = Copilot::ApprovalService.new(run: @run, decision: decision).perform
    if result[:success]
      render json: result[:message].push_event_data
    else
      render json: { error: result[:error] }, status: :unprocessable_entity
    end
  end
end
