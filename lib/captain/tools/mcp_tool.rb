class Captain::Tools::McpTool < RubyLLM::Tool
  MAX_RESULT_LENGTH = 4_000

  def initialize(mcp_tool, tracker: nil)
    @mcp_tool = mcp_tool
    @tracker = tracker
    super()
  end

  def name
    @mcp_tool.captain_name.presence || Captain::McpTool.captain_name_for(@mcp_tool.mcp_server_id, @mcp_tool.name)
  end

  def description
    definition['description'].presence || "Call #{@mcp_tool.name} on #{@mcp_tool.mcp_server.name}"
  end

  def parameters_schema
    schema = definition['input_schema']
    return { 'type' => 'object', 'properties' => {}, 'required' => [] } unless schema.is_a?(Hash)

    schema.deep_stringify_keys
  end

  def execute(arguments = nil, **keyword_arguments)
    started_at = Time.current
    parameters = build_parameters(arguments, keyword_arguments)
    @tracker&.record_tool_call(name, parameters)
    result = Captain::McpClient.new(@mcp_tool.mcp_server).call_tool(@mcp_tool.name, parameters)
    complete_call(parameters, result, started_at)
    result.to_s[0, MAX_RESULT_LENGTH]
  rescue StandardError => e
    duration_ms = ((Time.current - started_at) * 1000).round
    record_call(parameters || {}, nil, 'failed', e.message, duration_ms)
    @tracker&.record_failed_tool_result(name, e)
    "MCP tool error: #{e.message}"
  end

  private

  def build_parameters(arguments, keyword_arguments)
    parameters = {}
    parameters.merge!(arguments.stringify_keys) if arguments.is_a?(Hash)
    parameters.merge!(keyword_arguments.stringify_keys)
    apply_fixed_values(parameters)
  end

  def complete_call(parameters, result, started_at)
    duration_ms = ((Time.current - started_at) * 1000).round
    record_call(parameters, result, 'completed', nil, duration_ms)
    @tracker&.record_tool_result(name, result)
  end

  def definition
    @mcp_tool.approved_definition.to_h.stringify_keys
  end

  def apply_fixed_values(parameters)
    sources = @mcp_tool.param_sources.to_h
    sources.each do |param_name, entry|
      next unless entry.is_a?(Hash) && entry['source'] == 'fixed'

      parameters[param_name] = fixed_value(param_name, entry['value'])
    end
    parameters
  end

  def fixed_value(param_name, value)
    property = parameters_schema.dig('properties', param_name) || {}
    case property['type']
    when 'boolean'
      ActiveModel::Type::Boolean.new.cast(value)
    when 'integer'
      Integer(value.to_s, exception: false) || value
    when 'number'
      Float(value.to_s, exception: false) || value
    else
      value
    end
  end

  def record_call(arguments, result, status, error, duration_ms)
    Captain::McpToolCall.create!(
      account: @mcp_tool.account,
      assistant: @mcp_tool.mcp_server.assistant,
      mcp_server: @mcp_tool.mcp_server,
      mcp_tool: @mcp_tool,
      name: @mcp_tool.name,
      arguments: arguments,
      result: result.to_s,
      status: status,
      error: error,
      duration_ms: duration_ms
    )
  rescue StandardError => e
    Rails.logger.error("Failed to record Captain MCP tool call: #{e.message}")
  end
end
