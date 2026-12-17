class Captain::Tools::ScenarioHandoffTool < RubyLLM::Tool
  def initialize(scenario, runner:, tracker: nil)
    @scenario = scenario
    @runner = runner
    @tracker = tracker
    super()
  end

  def name
    @scenario.handoff_tool_name
  end

  def description
    "Delegate this conversation to the #{@scenario.title} scenario agent. #{@scenario.description}".strip
  end

  def parameters_schema
    { 'type' => 'object', 'properties' => {}, 'required' => [] }
  end

  def execute(arguments = nil, **keyword_arguments)
    parameters = {}
    parameters.merge!(arguments.stringify_keys) if arguments.is_a?(Hash)
    parameters.merge!(keyword_arguments.stringify_keys)
    @tracker&.record_tool_call(name, parameters)
    result = @runner.delegate_to_scenario(@scenario)
    @tracker&.record_tool_result(name, result)
    result
  rescue StandardError => e
    @tracker&.record_failed_tool_result(name, e)
    raise e
  end
end
