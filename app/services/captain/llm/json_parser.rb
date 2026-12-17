class Captain::Llm::JsonParser
  def self.parse_object(raw)
    parsed = parse(raw, '{', '}')
    parsed if parsed.is_a?(Hash)
  end

  def self.parse_array(raw)
    parsed = parse(raw, '[', ']')
    parsed if parsed.is_a?(Array)
  end

  def self.parse(raw, open_character, close_character)
    text = strip_code_fence(raw.to_s)
    parsed = parse_json(text)
    return parsed unless parsed.nil?

    start_index = text.index(open_character)
    end_index = text.rindex(close_character)
    return nil unless start_index && end_index && end_index >= start_index

    parse_json(text[start_index..end_index])
  end

  def self.parse_json(text)
    JSON.parse(text.to_s)
  rescue JSON::ParserError
    nil
  end

  def self.strip_code_fence(text)
    text.strip.sub(/\A```(?:json)?\s*/i, '').sub(/\s*```\z/, '').strip
  end

  private_class_method :parse_json, :strip_code_fence
end
