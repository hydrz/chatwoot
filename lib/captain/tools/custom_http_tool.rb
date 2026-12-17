class Captain::Tools::CustomHttpTool < RubyLLM::Tool
  MAX_RESPONSE_LENGTH = 4_000
  PARAM_TYPES = %w[string number boolean array object].freeze

  def initialize(custom_tool, tracker: nil)
    @custom_tool = custom_tool
    @tracker = tracker
    super()
  end

  def name
    @custom_tool.slug
  end

  def description
    @custom_tool.description.presence || @custom_tool.title.to_s
  end

  def parameters_schema
    properties = {}
    required = []
    Array(@custom_tool.param_schema).each do |parameter|
      next unless parameter.is_a?(Hash)

      parameter_name = parameter_value(parameter, 'name').to_s
      next if parameter_name.blank?

      type = parameter_value(parameter, 'type').to_s
      type = 'string' unless PARAM_TYPES.include?(type)
      properties[parameter_name] = {
        'type' => type,
        'description' => parameter_value(parameter, 'description').to_s
      }
      required << parameter_name if parameter_value(parameter, 'required')
    end
    { 'type' => 'object', 'properties' => properties, 'required' => required }
  end

  def execute(arguments = nil, **keyword_arguments)
    parameters = {}
    parameters.merge!(arguments.stringify_keys) if arguments.is_a?(Hash)
    parameters.merge!(keyword_arguments.stringify_keys)
    @tracker&.record_tool_call(name, parameters)
    executor = Captain::CustomToolHttpExecutor.new(tool: @custom_tool, parameters: parameters)
    result = executor.perform
    output = executor.render_response_template(result[:body]).to_s[0, MAX_RESPONSE_LENGTH]
    @tracker&.record_tool_result(name, output)
    output
  rescue StandardError => e
    @tracker&.record_failed_tool_result(name, e)
    "Custom tool error: #{e.message}"
  end

  private

  def parameter_value(parameter, key)
    parameter[key] || parameter[key.to_sym]
  end
end
