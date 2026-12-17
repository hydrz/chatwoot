class Api::V1::Accounts::Captain::AssistantStatsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::Assistant) }
  before_action :set_assistant

  def overview
    render json: stats_service.overview
  end

  def overview_summary
    render json: stats_service.overview_summary
  rescue StandardError => e
    Rails.logger.warn("Failed to build Captain overview summary: #{e.message}")
    render json: { points: [] }
  end

  def resolution_flow
    render json: stats_service.resolution_flow
  end

  def resolution_trend
    render json: stats_service.resolution_trend
  end

  def drilldown
    render json: stats_service.drilldown
  end

  private

  def set_assistant
    @assistant = Current.account.captain_assistants.find(params[:assistant_id])
  end

  def stats_service
    Captain::AssistantStatsService.new(assistant: @assistant, params: params.to_unsafe_h)
  end
end
