class Captain::ScenarioToolSuggestionService
  FEATURE = 'scenario_tool_suggestion'.freeze

  def initialize(assistant:, instruction:)
    @assistant = assistant
    @instruction = instruction.to_s
  end

  def perform
    return [] if @instruction.strip.blank?

    tools = Captain::ToolCatalog.tools_for(@assistant)
    return [] if tools.empty?

    raw = Captain::Llm::ChatClient.ask(
      feature: FEATURE,
      account: @assistant.account,
      instructions: system_prompt(tools),
      prompt: "Instruction:\n#{@instruction}"
    )
    parse_suggestions(raw, tools)
  rescue StandardError => e
    Rails.logger.warn("Scenario tool suggestion failed: #{e.message}")
    []
  end

  private

  def system_prompt(tools)
    catalog = tools.map do |tool|
      "- id: #{tool[:id]}, title: #{tool[:title]}, description: #{tool[:description]}"
    end.join("\n")
    <<~PROMPT.strip
      You match a support scenario instruction to the tools it refers to.
      Only choose tools from the catalog below. Never suggest a tool that is already linked in the instruction.
      Return only a strict JSON array of objects: [{"tool_id": "...", "phrase": "..."}].
      The phrase must be an exact substring of the instruction that mentions the tool.
      Return an empty JSON array when no tool is mentioned.

      Available tools:
      #{catalog}
    PROMPT
  end

  def parse_suggestions(raw, tools)
    parsed = Captain::Llm::JsonParser.parse_array(raw) || Captain::Llm::JsonParser.parse_object(raw)
    parsed = parsed['suggestions'] if parsed.is_a?(Hash)
    return [] unless parsed.is_a?(Array)

    tools_by_id = tools.index_by { |tool| tool[:id] }
    suggestions = Array(parsed).filter_map { |item| build_suggestion(item, tools_by_id) }
    suggestions.uniq { |suggestion| suggestion[:tool_id] }
  end

  def build_suggestion(item, tools_by_id)
    tool_id, phrase = suggestion_parts(item)
    tool = tools_by_id[tool_id.to_s]
    return if tool.blank?
    return if @instruction.include?("tool://#{tool[:id]}")

    {
      tool_id: tool[:id],
      tool_title: tool[:title],
      phrase: resolve_phrase(phrase, tool)
    }
  end

  def suggestion_parts(item)
    return [item, nil] if item.is_a?(String)
    return [nil, nil] unless item.is_a?(Hash)

    [hash_tool_id(item), item['phrase'] || item[:phrase]]
  end

  def hash_tool_id(item)
    item['tool_id'] || item[:tool_id] || item['toolId'] || item['id'] || item[:id]
  end

  def resolve_phrase(phrase, tool)
    candidates = [phrase, tool[:title], tool[:id]].compact_blank
    candidates.each do |candidate|
      match = @instruction.match(/#{Regexp.escape(candidate.to_s)}/i)
      return match[0] if match
    end
    phrase.presence || tool[:title]
  end
end
