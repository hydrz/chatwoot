class Api::V1::Accounts::Captain::AssistantsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::Assistant) }
  before_action :set_assistant, only: [:show, :update, :destroy]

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

  private

  def set_assistant
    @assistant = Current.account.captain_assistants.find(params[:id])
  end

  def approved_response_counts(assistants)
    Captain::AssistantResponse.approved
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
    params.require(:assistant).permit(
      :name,
      :description,
      response_guidelines: [],
      guardrails: [],
      config: config_keys
    )
  end

  def config_keys
    %i[
      product_name instructions temperature feature_faq feature_memory feature_citation
      feature_contact_attributes feature_document_auto_sync handoff_message resolution_message
      auto_resolve_mode auto_resolve_after send_inactivity_resolution_message
    ]
  end
end
