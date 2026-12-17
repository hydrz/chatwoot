class Api::V1::Accounts::Captain::AssistantsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::Assistant) }
  before_action :set_assistant, only: [:show, :update, :destroy, :playground, :faq_stats, :metrics, :summary, :drilldown]

  def index
    assistants = Current.account.captain_assistants.ordered.includes(:captain_inboxes).to_a
    counts = approved_response_counts(assistants)

    render json: {
      payload: assistants.map { |assistant| assistant_payload(assistant).merge(index_fields(assistant, counts)) },
      meta: { total_count: assistants.size, page: 1 }
    }
  end

  def show
    render json: assistant_payload(@assistant)
  end

  def create
    assistant = Current.account.captain_assistants.create!(assistant_params)
    render json: assistant_payload(assistant)
  end

  def update
    @assistant.with_lock do
      attrs = assistant_params
      attrs[:config] = @assistant.config.merge(attrs[:config].to_h) if attrs[:config]
      @assistant.update!(attrs)
    end
    render json: assistant_payload(@assistant)
  end

  def destroy
    @assistant.destroy
    head :no_content
  end

  def playground
    message = params[:message_content].presence || params[:message].presence
    return render json: { error: 'Message is required' }, status: :unprocessable_entity if message.blank?

    payload = Captain::AssistantPlaygroundService.new(assistant: @assistant, params: playground_params).perform
    broadcast_playground_response(payload)
    render json: payload
  rescue StandardError => e
    error_payload = { request_id: params[:request_id], error: e.message.presence || 'Playground failed', duration_ms: 0 }
    broadcast_playground_response(error_payload)
    render json: error_payload
  end

  def faq_stats
    render json: Captain::AssistantFaqStatsService.new(assistant: @assistant).perform
  end

  def metrics
    render json: stats_service.overview
  end

  def summary
    result = Captain::OverviewSummaryService.new(
      account: @assistant.account,
      assistant: @assistant,
      first_name: summary_first_name,
      stats: stats_service.overview,
      period: summary_period
    ).perform
    message = result.is_a?(Hash) ? result[:message].to_s : ''
    render json: { message: message.presence }
  rescue StandardError => e
    Rails.logger.warn("Failed to build Captain summary: #{e.message}")
    render json: { message: nil }
  end

  def drilldown
    render json: stats_service.drilldown
  end

  def tools
    assistant = Current.account.captain_assistants.find(params[:assistant_id])
    render json: Captain::ToolCatalog.tools_for(assistant).map do |tool|
      { id: tool[:id], name: tool[:id], title: tool[:title], description: tool[:description] }
    end
  end

  private

  def set_assistant
    @assistant = Current.account.captain_assistants.find(params[:id])
  end

  def stats_service
    Captain::AssistantStatsService.new(assistant: @assistant, params: params.to_unsafe_h)
  end

  def playground_params
    values = params.to_unsafe_h
    config = values['playground_config']
    values.merge('playground_config' => config.is_a?(Hash) ? config : {})
  end

  def broadcast_playground_response(payload)
    token = Current.user&.pubsub_token
    return if token.blank?

    data = payload.merge(account_id: Current.account.id).deep_stringify_keys
    ActionCableBroadcastJob.perform_later([token], 'captain.playground.response', data)
  end

  def summary_first_name
    name = Current.user&.available_name.presence || Current.user&.name.to_s
    name.to_s.split(' ').first.presence || 'there'
  end

  def summary_period
    stats_service.period_summary
  end

  def approved_response_counts(assistants)
    Captain::AssistantResponse
      .approved
      .where(assistant_id: assistants.map(&:id))
      .group(:assistant_id)
      .count
  end

  def index_fields(assistant, counts)
    {
      approved_responses_count: counts.fetch(assistant.id, 0),
      inbox_ids: assistant.captain_inboxes.map(&:inbox_id)
    }
  end

  def assistant_payload(assistant)
    {
      id: assistant.id,
      account_id: assistant.account_id,
      name: assistant.name,
      description: assistant.description,
      config: assistant.config,
      response_guidelines: assistant.response_guidelines || [],
      guardrails: assistant.guardrails || [],
      avatar_url: assistant.avatar_url,
      created_at: assistant.created_at.to_i,
      updated_at: assistant.updated_at.to_i
    }
  end

  def assistant_params
    permitted = params.require(:assistant).permit(
      :name,
      :description,
      response_guidelines: [],
      guardrails: [],
      config: config_keys
    )
    result = permitted.to_h
    audience = raw_audience
    result['config'] = (result['config'] || {}).merge('audience' => audience) unless audience.nil?
    result
  end

  def raw_audience
    raw_config = params[:assistant][:config]
    return unless raw_config.respond_to?(:key?)
    return unless raw_config.key?(:audience) || raw_config.key?('audience')

    audience = raw_config[:audience]
    audience.respond_to?(:to_unsafe_h) ? audience.to_unsafe_h.deep_stringify_keys : audience
  end

  def config_keys
    [
      :product_name, :instructions, :temperature, :feature_faq, :feature_memory, :feature_citation,
      :feature_contact_attributes, :feature_document_auto_sync, :handoff_message, :resolution_message,
      :welcome_message, :response_window, :auto_resolve_mode, :auto_resolve_after,
      :send_inactivity_resolution_message, { help_center_portal_ids: [] }
    ]
  end
end
