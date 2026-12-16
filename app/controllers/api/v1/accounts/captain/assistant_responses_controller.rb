class Api::V1::Accounts::Captain::AssistantResponsesController < Api::V1::Accounts::BaseController
  PER_PAGE = 25

  before_action -> { check_authorization(Captain::Assistant) }
  before_action :set_response, only: [:show, :update, :destroy]

  def index
    scope = filtered_responses
    page = current_page
    responses = scope.includes(:assistant, :documentable).limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a

    render json: {
      payload: responses.map { |response| response_payload(response) },
      meta: { total_count: scope.count, page: page }
    }
  end

  def show
    render json: response_payload(@response)
  end

  def create
    assistant = Current.account.captain_assistants.find_by(id: response_params[:assistant_id])
    response = Current.account.captain_assistant_responses.new(response_params.except(:assistant_id))
    response.assistant = assistant
    response.documentable = Current.user
    response.save!
    render json: response_payload(response)
  end

  def update
    @response.assistant = assistant_from_params if response_params.key?(:assistant_id)
    @response.update!(response_params.except(:assistant_id))
    render json: response_payload(@response)
  end

  def destroy
    @response.destroy
    head :no_content
  end

  private

  def current_account_responses
    Current.account.captain_assistant_responses.ordered
  end

  def filtered_responses
    scope = current_account_responses
    scope = scope.where(assistant_id: params[:assistant_id]) if params[:assistant_id].present?
    scope = filter_by_status(scope)
    scope = scope.matching(params[:search]) if params[:search].present?
    filter_by_document(scope)
  end

  def filter_by_status(scope)
    return scope if params[:status].blank?
    return scope.none unless Captain::AssistantResponse.statuses.key?(params[:status].to_s)

    scope.where(status: params[:status])
  end

  def filter_by_document(scope)
    return scope if params[:document_id].blank?

    scope.where(documentable_id: params[:document_id], documentable_type: 'Captain::Document')
  end

  def assistant_from_params
    Current.account.captain_assistants.find_by(id: response_params[:assistant_id])
  end

  def set_response
    @response = current_account_responses.find(params[:id])
  end

  def current_page
    page = params[:page].to_i
    page.positive? ? page : 1
  end

  def response_params
    params.require(:assistant_response).permit(:question, :answer, :assistant_id)
  end

  def response_payload(response)
    payload = {
      id: response.id,
      account_id: response.account_id,
      question: response.question,
      answer: response.answer,
      status: response.status,
      edited: response.edited,
      assistant: assistant_payload(response.assistant),
      created_at: response.created_at.to_i,
      updated_at: response.updated_at.to_i
    }
    documentable = documentable_payload(response)
    payload[:documentable] = documentable if documentable
    payload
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

  def documentable_payload(response)
    documentable = response.documentable
    return if documentable.blank?

    payload = { type: response.documentable_type }
    case response.documentable_type
    when 'Captain::Document'
      payload.merge(id: documentable.id, name: documentable.name, external_link: documentable.external_link)
    when 'Conversation'
      payload.merge(id: documentable.display_id, display_id: documentable.display_id)
    when 'User'
      payload.merge(id: documentable.id, email: documentable.email, available_name: documentable.available_name)
    else
      payload.merge(id: documentable.id)
    end
  end
end
