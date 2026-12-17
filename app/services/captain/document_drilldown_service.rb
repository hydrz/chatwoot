class Captain::DocumentDrilldownService
  PER_PAGE = 25

  def initialize(document:, page: nil)
    @document = document
    @page = page
  end

  def perform
    scope = @document.assistant_responses.order(created_at: :desc, id: :desc)
    responses = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    {
      payload: responses.map { |response| response_payload(response) },
      meta: {
        current_page: page,
        total_count: scope.count,
        conversation_count: conversation_count
      }
    }
  end

  private

  def page
    value = @page.to_i
    value.positive? ? value : 1
  end

  def response_payload(response)
    {
      id: response.id,
      document_id: response.documentable_id,
      question: response.question,
      answer: response.answer,
      status: response.status,
      edited: response.edited,
      assistant_id: response.assistant_id,
      created_at: response.created_at.to_i,
      updated_at: response.updated_at.to_i
    }
  end

  def conversation_count
    sessions = Captain::AgentSession.where(account_id: @document.account_id, assistant_id: @document.assistant_id)
                                    .pluck(:subject_type, :subject_id, :cited_document_ids, :document_ids)
    selected = sessions.select do |subject_type, _subject_id, cited_ids, document_ids|
      subject_type == 'Conversation' && (Array(cited_ids).include?(@document.id) || Array(document_ids).include?(@document.id))
    end
    selected.map { |_subject_type, subject_id, _cited_ids, _document_ids| subject_id }.uniq.size
  end
end
