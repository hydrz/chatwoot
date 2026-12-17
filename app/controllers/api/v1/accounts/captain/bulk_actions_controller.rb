class Api::V1::Accounts::Captain::BulkActionsController < Api::V1::Accounts::BaseController
  def create
    if params[:conversation_ids].present?
      handle_conversation_action
    elsif params[:type].present?
      handle_resource_action
    else
      render_invalid_action
    end
  end

  private

  def handle_conversation_action
    return render_invalid_action unless requested_action == 'respond'

    ids = Array(params[:conversation_ids]).map(&:to_i).uniq
    count = enqueue_assistant_responses(resolve_conversations(ids))
    render json: { count: count }
  end

  def enqueue_assistant_responses(conversations)
    count = 0
    conversations.each do |conversation|
      assistant = conversation.inbox&.captain_assistant
      next unless assistant

      Captain::Conversation::ResponseBuilderJob.perform_later(conversation, assistant)
      count += 1
    end
    count
  end

  def resolve_conversations(ids)
    scope = Current.account.conversations.includes(:inbox)
    matches = scope.where(id: ids).to_a
    remaining = ids - matches.map(&:id)
    matches + (remaining.empty? ? [] : scope.where(display_id: remaining).to_a)
  end

  def requested_action
    raw = request.request_parameters
    (raw['action'] || raw[:action] || params[:action_name]).presence || 'respond'
  end

  def handle_resource_action
    case params[:type].to_s.camelize
    when 'AssistantDocument' then handle_documents
    when 'AssistantResponse' then handle_responses
    else render_invalid_action
    end
  end

  def handle_documents
    ids = requested_ids
    case resource_action
    when 'delete'
      count = destroy_records(Current.account.captain_documents.where(id: ids))
      render json: { ids: ids, count: count }
    when 'sync'
      render json: sync_documents(ids)
    else
      render_invalid_action
    end
  end

  def sync_documents(ids)
    queued_ids = []
    Current.account.captain_documents.where(id: ids).find_each do |document|
      next unless document.web?

      document.update!(sync_status: :syncing)
      Captain::Documents::PerformSyncJob.perform_later(document)
      queued_ids << document.id
    end
    { ids: queued_ids, count: queued_ids.size }
  end

  def handle_responses
    return render_invalid_action unless resource_action == 'delete'

    ids = requested_ids
    count = destroy_records(Current.account.captain_assistant_responses.where(id: ids))
    render json: { ids: ids, count: count }
  end

  def destroy_records(scope)
    records = scope.to_a
    records.each(&:destroy!)
    records.size
  end

  def requested_ids
    Array(params[:ids]).map(&:to_i).uniq
  end

  def resource_action
    fields = params[:fields]
    fields = fields.to_unsafe_h if fields.respond_to?(:to_unsafe_h)
    (fields || {}).with_indifferent_access[:status].to_s
  end

  def render_invalid_action
    render json: { error: 'Invalid bulk action' }, status: :unprocessable_entity
  end
end
