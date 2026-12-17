class Captain::AssistantFaqStatsService
  def initialize(assistant:)
    @assistant = assistant
  end

  def perform
    approved_count = assistant_responses_count
    suggestion_count = open_suggestions_count
    total = approved_count + suggestion_count
    distribution = hit_distribution
    counts_payload(approved_count, suggestion_count, total).merge(hit_payload(distribution))
  end

  private

  def counts_payload(approved_count, suggestion_count, total)
    {
      documents: documents_count,
      document_count: documents_count,
      documents_count: documents_count,
      faqs: approved_count,
      faqs_count: approved_count,
      total_faqs: approved_count,
      approved: approved_count,
      suggestions: suggestion_count,
      coverage: total.zero? ? 0 : (approved_count.to_f / total * 100).round(1)
    }
  end

  def hit_payload(distribution)
    total_hits = distribution.sum { |item| item[:hits] }
    {
      total_hits: total_hits,
      hit_count: total_hits,
      hit_distribution: distribution,
      faq_hits: distribution,
      hit_counts: distribution.each_with_object({}) { |item, counts| counts[item[:faq_id]] = item[:hits] }
    }
  end

  def assistant_responses_count
    Captain::AssistantResponse.where(account_id: @assistant.account_id, assistant_id: @assistant.id).count
  end

  def documents_count
    Captain::Document.where(account_id: @assistant.account_id, assistant_id: @assistant.id).count
  end

  def open_suggestions_count
    Captain::FaqSuggestion.where(account_id: @assistant.account_id, assistant_id: @assistant.id, status: :open).count
  end

  def hit_distribution
    session_scope = Captain::AgentSession.where(account_id: @assistant.account_id, assistant_id: @assistant.id)
    hit_ids = session_scope.pluck(:used_faq_ids, :faq_ids).flat_map do |used_ids, faq_ids|
      ids = Array(used_ids).presence || Array(faq_ids)
      ids.filter_map { |id| Integer(id, exception: false) }
    end
    counts = hit_ids.tally
    questions = Captain::AssistantResponse.where(id: counts.keys).pluck(:id, :question).to_h
    mapped = counts.map do |faq_id, hits|
      { faq_id: faq_id, question: questions[faq_id], hits: hits }
    end
    mapped.sort_by { |item| [-item[:hits], item[:faq_id]] }
  end
end
