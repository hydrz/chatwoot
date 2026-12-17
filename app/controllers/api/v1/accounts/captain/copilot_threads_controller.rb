class Api::V1::Accounts::Captain::CopilotThreadsController < Api::V1::Accounts::BaseController
  PER_PAGE = 20

  before_action :set_thread, only: [:stop]

  def index
    scope = Current.account.copilot_threads.where(user: Current.user).ordered
    page = current_page
    threads = scope.includes(:assistant).limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    render json: {
      payload: threads.map(&:push_event_data),
      meta: { total_count: scope.count, page: page }
    }
  end

  def create
    attrs = thread_params
    message = extract_message(attrs)
    message_provided = attrs.key?(:message)
    return render_limit_exceeded if message_provided && message.present? && usage_exceeded?

    thread = nil
    ActiveRecord::Base.transaction do
      thread = build_thread(attrs)
      thread.save!
      run_turn(thread, attrs, message) if message_provided
    end
    render json: thread.reload.push_event_data
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.first }, status: :unprocessable_entity
  end

  def stop
    Copilot::StopService.new(thread: @thread).perform
    head :ok
  end

  private

  def set_thread
    @thread = Current.account.copilot_threads.find(params[:id])
  end

  def build_thread(attrs)
    thread = Current.account.copilot_threads.new(user: Current.user, title: attrs[:title].to_s)
    thread.assistant = Current.account.captain_assistants.find_by(id: attrs[:assistant_id]) if attrs[:assistant_id].present?
    thread
  end

  def run_turn(thread, attrs, message)
    Copilot::TurnService.new(
      thread: thread, account: Current.account, user: Current.user, message: message,
      context: { conversation_id: attrs[:conversation_id], assistant_id: attrs[:assistant_id], request_type: attrs[:request_type] }
    ).perform
  end

  def usage_exceeded?
    Copilot::UsageLimitService.new(account: Current.account).exceeded?
  end

  def render_limit_exceeded
    render json: { error: I18n.t('captain.copilot_limit') }, status: :unprocessable_entity
  end

  def thread_params
    permitted = params.permit(:assistant_id, :title, :conversation_id, :message, :request_type)
    wrapped = params[:copilot_thread]
    return permitted unless wrapped.is_a?(ActionController::Parameters)

    # Rails parameter wrapping only copies model attributes into the wrapper,
    # so merge it over the top-level params instead of replacing them.
    permitted.merge(wrapped.permit(:assistant_id, :title, :conversation_id, :message, :request_type))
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
