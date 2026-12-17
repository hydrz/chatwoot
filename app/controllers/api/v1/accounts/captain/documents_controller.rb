class Api::V1::Accounts::Captain::DocumentsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25
  STALE_AFTER = 7.days

  before_action -> { check_authorization(Captain::Document) }
  before_action :set_document, only: [:show, :destroy, :sync, :drilldown]

  def index
    scope = filtered_documents
    page = current_page
    documents = scope.includes(:assistant).limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    counts = response_counts(documents)

    render json: {
      payload: documents.map { |document| document_payload(document, counts: counts) },
      meta: { total_count: scope.count, page: page }
    }
  end

  def show
    render json: document_payload(@document)
  end

  def create
    assistant = Current.account.captain_assistants.find_by(id: document_params[:assistant_id])
    document = Current.account.captain_documents.new(document_params.except(:assistant_id))
    document.assistant = assistant
    document.save!
    render json: document_payload(document)
  end

  def destroy
    @document.destroy
    head :no_content
  end

  def sync
    return render_non_web_sync_error unless @document.web?

    @document.update!(sync_status: :syncing)
    Captain::Documents::PerformSyncJob.perform_later(@document)
    render json: document_payload(@document)
  end

  # Phase 6 will populate document usage drilldown data.
  def drilldown
    render json: {
      payload: [],
      meta: { current_page: current_page, total_count: 0, conversation_count: 0 }
    }
  end

  private

  def current_account_documents
    Current.account.captain_documents
  end

  def filtered_documents
    scope = current_account_documents
    scope = scope.where(assistant_id: params[:assistant_id]) if params[:assistant_id].present?
    scope = scope.matching(params[:search_key]) if params[:search_key].present?
    scope = filter_by_sync_status(scope)
    scope = filter_by_source(scope)
    sort_documents(scope)
  end

  def filter_by_sync_status(scope)
    return scope if params[:filter].blank?

    case params[:filter].to_s
    when 'syncing', 'synced', 'failed'
      scope.where(sync_status: params[:filter])
    when 'stale'
      scope.synced.where(last_synced_at: ...STALE_AFTER.ago)
    else
      scope.none
    end
  end

  def filter_by_source(scope)
    link = Captain::Document.arel_table[:external_link].lower
    case params[:source].to_s
    when 'pdf'
      scope.where(link.matches('pdf:%'))
    when 'web'
      scope.where(link.matches('http://%').or(link.matches('https://%')))
    else
      scope
    end
  end

  def sort_documents(scope)
    # Phase 6 adds usage statistics; until then most_used falls back to newest documents.
    case params[:sort].to_s
    when 'name'
      scope.order(:name, :id)
    when 'last_synced_at'
      scope.order(last_synced_at: :desc, id: :desc)
    when 'recently_updated'
      scope.order(updated_at: :desc, id: :desc)
    else
      scope.ordered
    end
  end

  def set_document
    @document = current_account_documents.find(params[:id])
  end

  def current_page
    page = params[:page].to_i
    page.positive? ? page : 1
  end

  def document_params
    params.require(:document).permit(
      :assistant_id, :name, :external_link, :pdf_file, :markdown_file, :markdown_content
    )
  end

  def render_non_web_sync_error
    key = @document.pdf? ? 'captain.sync_not_supported_for_pdf' : 'captain.sync_not_supported_for_file'
    render json: { error: I18n.t(key) }, status: :unprocessable_entity
  end

  def response_counts(documents)
    Captain::AssistantResponse
      .where(documentable_type: 'Captain::Document', documentable_id: documents.map(&:id))
      .group(:documentable_id)
      .count
  end

  def document_payload(document, counts: nil)
    basic_payload(document).merge(
      content: document.content,
      metadata: document.metadata,
      responses_count: responses_count_for(document, counts)
    )
  end

  def basic_payload(document)
    identity_payload(document).merge(sync_payload(document)).merge(attachment_payload(document))
  end

  def identity_payload(document)
    {
      id: document.id, account_id: document.account_id, assistant_id: document.assistant_id,
      name: document.name, external_link: document.external_link,
      assistant: assistant_payload(document.assistant),
      created_at: document.created_at.to_i, updated_at: document.updated_at.to_i
    }
  end

  def sync_payload(document)
    {
      status: document.status, sync_status: document.sync_status,
      last_synced_at: document.last_synced_at&.to_i,
      last_sync_attempted_at: document.last_sync_attempted_at&.to_i,
      last_sync_error_code: document.metadata&.dig('last_sync_error_code'),
      sync_in_progress: document.syncing?, pdf_document: document.pdf?,
      markdown_document: document.markdown?, syncable: document.web?,
      display_url: document.web? ? document.external_link : nil
    }
  end

  def attachment_payload(document)
    {
      pdf_file_url: attachment_url(document.pdf_file),
      markdown_file_url: attachment_url(document.markdown_file)
    }
  end

  def responses_count_for(document, counts)
    return document.assistant_responses.count if counts.nil?

    counts.fetch(document.id, 0)
  end

  def attachment_url(attachment)
    return unless attachment.attached?

    Rails.application.routes.url_helpers.rails_blob_url(attachment.blob)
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
