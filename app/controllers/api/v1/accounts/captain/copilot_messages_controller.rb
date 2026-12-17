class Api::V1::Accounts::Captain::CopilotMessagesController < Api::V1::Accounts::BaseController
  PER_PAGE = 50

  before_action :set_thread

  def index
    scope = @thread.messages.order(:created_at, :id)
    page = current_page
    messages = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    render json: {
      payload: messages.map(&:push_event_data),
      meta: { total_count: scope.count, page: page }
    }
  end

  def create
    attrs = message_params
    return render_limit_exceeded if Copilot::UsageLimitService.new(account: Current.account).exceeded?

    result = run_turn(attrs)
    render json: result[:user_message].push_event_data
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.first }, status: :unprocessable_entity
  end

  private

  def set_thread
    @thread = Current.account.copilot_threads.find(params[:copilot_thread_id])
  end

  def run_turn(attrs)
    Copilot::TurnService.new(
      thread: @thread, account: Current.account, user: Current.user, message: extract_message(attrs),
      context: { conversation_id: attrs[:conversation_id], assistant_id: attrs[:assistant_id], request_type: attrs[:request_type] }
    ).perform
  end

  def render_limit_exceeded
    render json: { error: I18n.t('captain.copilot_limit') }, status: :unprocessable_entity
  end

  def message_params
    permitted = params.permit(:assistant_id, :conversation_id, :message, :request_type)
    wrapped = params[:copilot_message]
    return permitted unless wrapped.is_a?(ActionController::Parameters)

    # Rails parameter wrapping only copies model attributes into the wrapper,
    # so merge it over the top-level params instead of replacing them.
    permitted.merge(wrapped.permit(:assistant_id, :conversation_id, :message, :request_type))
  end

  def extract_message(attrs)
    raw = attrs[:message]
    return raw[:content] || raw['content'] if raw.is_a?(ActionController::Parameters) || raw.is_a?(Hash)

    raw
  end

  def current_page
    page = params[:page].to_i
    page.positive? ? page : 1
  end
end
