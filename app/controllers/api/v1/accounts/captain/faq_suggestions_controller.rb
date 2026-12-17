class Api::V1::Accounts::Captain::FaqSuggestionsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25

  before_action -> { check_authorization(Captain::FaqSuggestion) }
  before_action :set_suggestion, only: [:show, :update, :approve, :dismiss, :drilldown]

  def index
    scope = filtered_suggestions
    page = current_page
    suggestions = scope.includes(:assistant).limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a

    render json: {
      payload: suggestions.map { |suggestion| suggestion_payload(suggestion) },
      meta: { total_count: scope.count, page: page }
    }
  end

  def show
    render json: suggestion_payload(@suggestion, include_observations: true)
  end

  def drilldown
    scope = @suggestion.faq_observations.includes(:conversation).order(:created_at, :id)
    page = current_page
    observations = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    render json: {
      payload: observations.map { |observation| observation_payload(observation) },
      meta: { current_page: page, total_count: scope.count }
    }
  end

  def update
    updated = @suggestion.with_lock do
      next false unless @suggestion.open?

      @suggestion.update!(suggestion_params)
      true
    end
    return render_not_open unless updated

    render json: suggestion_payload(@suggestion)
  end

  def approve
    edits = suggestion_params
    approved = @suggestion.with_lock do
      next false unless @suggestion.open?

      question = edits.key?('question') ? edits['question'] : @suggestion.question
      answer = edits.key?('answer') ? edits['answer'] : @suggestion.answer
      @suggestion.update!(question: question, answer: answer, status: :approved)
      Captain::AssistantResponse.create!(
        assistant: @suggestion.assistant,
        account: @suggestion.account,
        question: question,
        answer: answer,
        status: :approved
      )
      true
    end
    return render_not_open unless approved

    render json: suggestion_payload(@suggestion)
  end

  def dismiss
    dismissed = @suggestion.with_lock do
      next false unless @suggestion.open?

      @suggestion.update!(status: :dismissed)
      true
    end
    return render_not_open unless dismissed

    render json: suggestion_payload(@suggestion)
  end

  private

  def current_account_suggestions
    Current.account.captain_faq_suggestions
  end

  def filtered_suggestions
    scope = current_account_suggestions
    scope = scope.for_assistant(params[:assistant_id]) if params[:assistant_id].present?
    scope = filter_by_status(scope)
    scope = scope.matching(params[:search]) if params[:search].present?
    scope.ordered
  end

  def filter_by_status(scope)
    status = params[:status].presence || 'open'
    return scope.none unless Captain::FaqSuggestion.statuses.key?(status.to_s)

    scope.where(status: status)
  end

  def set_suggestion
    @suggestion = current_account_suggestions.find(params[:id])
  end

  def current_page
    page = params[:page].to_i
    page.positive? ? page : 1
  end

  def suggestion_params
    params[:faq_suggestion]&.permit(:question, :answer) || {}
  end

  def render_not_open
    render json: { error: I18n.t('captain.faq_suggestions.not_open') }, status: :unprocessable_entity
  end

  def suggestion_payload(suggestion, include_observations: false)
    payload = {
      id: suggestion.id,
      question: suggestion.question,
      answer: suggestion.answer,
      language: suggestion.language,
      source_count: suggestion.source_count,
      status: suggestion.status,
      assistant_id: suggestion.assistant_id,
      assistant: assistant_payload(suggestion.assistant),
      created_at: suggestion.created_at.to_i,
      updated_at: suggestion.updated_at.to_i
    }
    payload[:observations] = observations_payload(suggestion) if include_observations
    payload
  end

  def observations_payload(suggestion)
    suggestion.faq_observations.includes(:conversation).order(:created_at, :id).map do |observation|
      observation_payload(observation)
    end
  end

  def observation_payload(observation)
    {
      id: observation.id,
      conversation_id: observation.conversation_id,
      faq_suggestion_id: observation.faq_suggestion_id,
      generated_question: observation.generated_question,
      generated_answer: observation.generated_answer,
      language: observation.language,
      status: observation.status,
      conversation: {
        id: observation.conversation.id,
        display_id: observation.conversation.display_id
      },
      created_at: observation.created_at.to_i,
      updated_at: observation.updated_at.to_i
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
end
