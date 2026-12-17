class Captain::Assistant::PromptBuilder
  def initialize(assistant:, include_scenarios: true, response_guidelines: nil, guardrails: nil, knowledge_text: nil)
    @assistant = assistant
    @include_scenarios = include_scenarios
    @response_guidelines = response_guidelines
    @guardrails = guardrails
    @knowledge_text = knowledge_text
  end

  def perform
    sections = [base_prompt]
    append_guidelines(sections)
    append_guardrails(sections)
    append_knowledge(sections)
    append_scenarios(sections) if @include_scenarios
    sections.join("\n\n")
  end

  private

  def base_prompt
    <<~PROMPT.strip
      You are #{@assistant.name}, an AI customer support assistant for #{@assistant.product_name.presence || 'this product'}.
      #{@assistant.description}
      #{@assistant.instructions.presence}

      Use the faq_lookup tool to search the knowledge base before answering.
      Only answer using information returned by faq_lookup.
      If no relevant FAQ is found, call the handoff tool to transfer the conversation to a human agent.
      Never guess or invent an answer. Keep replies concise and polite.
    PROMPT
  end

  def append_guidelines(sections)
    guidelines = Array(@response_guidelines.nil? ? @assistant.response_guidelines : @response_guidelines).compact_blank
    return if guidelines.empty?

    sections << "Response guidelines:\n#{guidelines.map { |guideline| "- #{guideline}" }.join("\n")}"
  end

  def append_guardrails(sections)
    guardrails = Array(@guardrails.nil? ? @assistant.guardrails : @guardrails).compact_blank
    return if guardrails.empty?

    sections << "Guardrails:\n#{guardrails.map { |guardrail| "- #{guardrail}" }.join("\n")}"
  end

  def append_knowledge(sections)
    return if @knowledge_text.blank?

    sections << "Temporary knowledge:\n#{@knowledge_text}"
  end

  def append_scenarios(sections)
    scenarios = @assistant.scenarios.enabled.order(:id).to_a
    return if scenarios.empty?

    lines = scenarios.map do |scenario|
      "- #{scenario.title}: #{scenario.description} (use tool #{scenario.handoff_tool_name})"
    end
    sections << "You can delegate to these scenario agents when relevant:\n#{lines.join("\n")}"
  end
end
