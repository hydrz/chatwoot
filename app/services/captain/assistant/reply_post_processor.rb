class Captain::Assistant::ReplyPostProcessor
  MAX_RESPONSE_LENGTH = 10_000
  TOOL_CALL_LEAK_PATTERNS = [
    %r{</?\s*tool_call\b}i,
    /<\|tool_call\|>/i,
    /"\s*(?:function_call|tool_calls?)\s*"\s*:/i,
    /\{\s*"name"\s*:\s*"[^"]+"\s*,\s*"arguments"\s*:/i,
    /"name"\s*:\s*"[a-z0-9_]+"\s*,\s*"arguments"\s*:/i
  ].freeze
  COMPRESSION_PROMPT = <<~PROMPT.strip.freeze
    Rewrite the customer support reply so it is shorter than #{MAX_RESPONSE_LENGTH} characters.
    Keep the same meaning, tone, and language. Return only the rewritten reply.
  PROMPT

  def initialize(assistant:, conversation:, model:)
    @assistant = assistant
    @conversation = conversation
    @model = model
  end

  def leaked_tool_call?(content)
    content.to_s.match?(Regexp.union(TOOL_CALL_LEAK_PATTERNS))
  end

  def finalize(content, tracker:)
    content, error_handled = enforce_response_length(content, tracker)
    content = append_citations(content, tracker) unless error_handled
    content = content[0, MAX_RESPONSE_LENGTH] if content.length > MAX_RESPONSE_LENGTH
    [content, error_handled]
  end

  def error_handoff(tracker:, reason:)
    if @conversation.blank?
      tracker.record_handoff(reason_category: 'tool_failure')
      tracker.record_handoff_action(from_title: @assistant.name, to_title: 'Human agent', reason: reason)
      return
    end

    Captain::Tools::HandoffTool.new(@assistant, conversation: @conversation, tracker: tracker)
                               .execute(reason: reason, reason_category: 'tool_failure')
  rescue StandardError => e
    Rails.logger.error("Failed to hand off Captain conversation on error: #{e.message}")
  end

  private

  def enforce_response_length(content, tracker)
    return [content, false] if content.length <= MAX_RESPONSE_LENGTH

    shortened = compress_reply(content).to_s.strip
    candidate = shortened.presence || content
    if candidate.length > MAX_RESPONSE_LENGTH
      candidate = candidate[0, MAX_RESPONSE_LENGTH]
      error_handoff(tracker: tracker, reason: 'Response exceeded maximum length')
      return [candidate, true]
    end
    [candidate, false]
  end

  def compress_reply(content)
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      options = Captain::ResponsesConfig.options(model: @model, temperature: nil, feature: 'assistant')
      chat = context.chat(model: @model, **options.slice(:protocol))
      chat.with_thinking(**options[:thinking]) if options[:thinking]
      chat.with_temperature(options[:temperature]) if options[:temperature]
      chat.with_instructions(COMPRESSION_PROMPT)
      chat.ask(content).content.to_s
    end
  rescue StandardError => e
    Rails.logger.warn("Failed to compress Captain reply: #{e.message}")
    nil
  end

  def append_citations(content, tracker)
    return content unless @assistant.feature_citation

    lines = tracker.citations.map { |citation| "来源：#{citation[:name]} #{citation[:url]}" }
    return content if lines.empty?

    [content.presence, lines.join("\n")].compact.join("\n\n")
  end

  def llm_credential
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || LlmConstants::OPENAI_API_ENDPOINT
    {
      api_key: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      api_base: "#{endpoint.chomp('/')}/v1"
    }
  end
end
