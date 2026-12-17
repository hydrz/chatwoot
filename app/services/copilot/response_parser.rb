class Copilot::ResponseParser
  ACTIONS = %w[
    resolve_conversation add_label remove_label assign_agent assign_team set_priority add_private_note
  ].freeze
  ACTION_ALIASES = {
    'add_labels' => 'add_label',
    'remove_labels' => 'remove_label',
    'set_conversation_priority' => 'set_priority'
  }.freeze
  Result = Struct.new(:content, :action, keyword_init: true)

  def initialize(raw:)
    @raw = raw.to_s.strip
  end

  def parse
    json, surrounding_text = extract_json
    return Result.new(content: @raw, action: nil) unless json.is_a?(Hash)

    parse_hash(json, surrounding_text) || Result.new(content: @raw, action: nil)
  end

  private

  def extract_json
    parsed = parse_json(@raw)
    return [parsed, ''] if parsed.is_a?(Hash)

    fenced = extract_fenced_json
    return fenced if fenced

    object = extract_braced_object(@raw)
    parsed = parse_json(object)
    return [parsed, @raw.sub(object.to_s, '').strip] if parsed.is_a?(Hash)

    [nil, @raw]
  end

  def extract_fenced_json
    match = @raw.match(/```(?:json)?\s*(\{.*\})\s*```/mi)
    return unless match

    parsed = parse_json(match[1])
    [parsed, @raw.sub(match[0], '').strip] if parsed.is_a?(Hash)
  end

  def extract_braced_object(text)
    start_index = text.index('{')
    end_index = text.rindex('}')
    text[start_index..end_index] if start_index && end_index && end_index >= start_index
  end

  def parse_json(text)
    JSON.parse(text.to_s)
  rescue JSON::ParserError
    nil
  end

  def parse_hash(hash, surrounding_text)
    action_data = extract_action_data(hash)
    content = extract_content(hash, surrounding_text)
    return Result.new(content: content, action: nil) if action_data.nil?

    action_name, params = normalize_action(action_data, hash)
    Result.new(content: content, action: action_name ? { action: action_name, params: params } : nil)
  end

  def extract_action_data(hash)
    %w[suggested_action action_proposal suggestion action].each do |key|
      value = hash[key] || hash[key.to_sym]
      return value if value.present?
    end
    nil
  end

  def extract_content(hash, surrounding_text)
    %w[content message reply answer text].each do |key|
      value = hash[key] || hash[key.to_sym]
      return value.to_s if value.is_a?(String) && value.present?
    end
    surrounding_text.to_s
  end

  def normalize_action(action_data, hash)
    name, raw_params = action_parts(action_data, hash)
    name = ACTION_ALIASES.fetch(name.to_s, name.to_s)
    return [nil, nil] unless ACTIONS.include?(name)

    params = raw_params.is_a?(Hash) ? raw_params.to_h.stringify_keys : {}
    [name, params]
  end

  def action_parts(action_data, hash)
    return action_parts_from_hash(action_data, hash) if action_data.is_a?(Hash)

    [action_data.to_s, hash.except('action', 'content', 'message', 'reply', 'answer', 'text', 'suggested_action')]
  end

  def action_parts_from_hash(action_data, hash)
    name = action_data['action'] || action_data['type'] || action_data['name'] || hash['action']
    raw_params = action_data['params'] || action_data['arguments'] || action_data['values']
    raw_params ||= action_data.except('action', 'type', 'name', 'content', 'message', 'reply', 'answer', 'text')
    [name, raw_params]
  end
end
