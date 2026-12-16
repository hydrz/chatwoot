class Captain::Tools::FaqLookupTool < RubyLLM::Tool
  description 'Search the assistant FAQ knowledge base for relevant answers'
  parameters type: 'object',
             required: %w[query],
             properties: {
               query: { type: 'string', description: 'The customer question or topic to search for' }
             }

  def initialize(assistant)
    @assistant = assistant
    super()
  end

  def name
    'faq_lookup'
  end

  def execute(query:)
    embedding = Captain::Llm::EmbeddingService.new.call(query)
    responses = Captain::AssistantResponse.search(@assistant, embedding).to_a
    return "No relevant FAQs found for: #{query}" if responses.empty?

    format_responses(responses)
  end

  private

  def format_responses(responses)
    responses.map do |response|
      "FAQ result:\nQuestion: #{response.question}\nAnswer: #{response.answer}\n"
    end.join("\n")
  end
end
