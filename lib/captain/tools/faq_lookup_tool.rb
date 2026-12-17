class Captain::Tools::FaqLookupTool < RubyLLM::Tool
  description 'Search the assistant FAQ knowledge base for relevant answers'
  parameters type: 'object',
             required: %w[query],
             properties: {
               query: { type: 'string', description: 'The customer question or topic to search for' }
             }

  def initialize(assistant, tracker: nil, top_k: nil)
    @assistant = assistant
    @tracker = tracker
    @top_k = top_k
    super()
  end

  def name
    'faq_lookup'
  end

  def execute(query:)
    @tracker&.record_tool_call(name, { 'query' => query })
    embedding = Captain::Llm::EmbeddingService.new.call(query)
    responses = search_responses(embedding)
    result = if responses.empty?
               "No relevant FAQs found for: #{query}"
             else
               @tracker&.record_faq_responses(responses)
               format_responses(responses)
             end
    @tracker&.record_tool_result(name, result)
    result
  rescue StandardError => e
    @tracker&.record_failed_tool_result(name, e)
    raise e
  end

  private

  def search_responses(embedding)
    scope = if @top_k
              Captain::AssistantResponse.search(@assistant, embedding, limit: @top_k)
            else
              Captain::AssistantResponse.search(@assistant, embedding)
            end
    scope.to_a
  end

  def format_responses(responses)
    responses.map do |response|
      lines = [
        'FAQ result:',
        "Question: #{response.question}",
        "Answer: #{response.answer}"
      ]
      source = source_line(response)
      lines << source if source.present?
      "#{lines.join("\n")}\n"
    end.join("\n")
  end

  def source_line(response)
    document = response.documentable
    return unless document.is_a?(Captain::Document)
    return if document.pdf?
    return unless Captain::PublicUrlValidator.valid?(document.external_link)

    "Source: #{document.name.presence || document.external_link} #{document.external_link}"
  end
end
