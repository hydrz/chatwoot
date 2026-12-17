class Captain::Tools::FaqLookupTool < RubyLLM::Tool
  description 'Search the assistant FAQ knowledge base for relevant answers'
  parameters type: 'object',
             required: %w[query],
             properties: {
               query: { type: 'string', description: 'The customer question or topic to search for' }
             }

  def initialize(assistant, tracker: nil)
    @assistant = assistant
    @tracker = tracker
    super()
  end

  def name
    'faq_lookup'
  end

  def execute(query:)
    @tracker&.record_tool_call(name, { 'query' => query })
    embedding = Captain::Llm::EmbeddingService.new.call(query)
    responses = Captain::AssistantResponse.search(@assistant, embedding).to_a
    return "No relevant FAQs found for: #{query}" if responses.empty?

    @tracker&.record_faq_responses(responses)
    format_responses(responses)
  end

  private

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
