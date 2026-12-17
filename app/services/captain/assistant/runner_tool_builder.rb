class Captain::Assistant::RunnerToolBuilder
  def initialize(assistant:, conversation:, tracker:, options: {})
    @assistant = assistant
    @conversation = conversation
    @tracker = tracker
    @runner = options[:runner]
    @source = options[:source] || 'conversation'
    @playground_config = options[:playground_config]
  end

  def build(scenario: nil, allow_scenarios: true)
    tools = [faq_lookup_tool, handoff_tool]
    tools.concat(custom_tools(scenario))
    tools.concat(scenario_tools) if allow_scenarios && scenario.nil?
    tools.concat(mcp_tools)
    tools
  end

  private

  def faq_lookup_tool
    Captain::Tools::FaqLookupTool.new(@assistant, tracker: @tracker)
  end

  def handoff_tool
    if playground?
      Captain::Tools::PlaygroundHandoffTool.new(@assistant, tracker: @tracker)
    else
      Captain::Tools::HandoffTool.new(@assistant, conversation: @conversation, tracker: @tracker)
    end
  end

  def custom_tools(scenario)
    tools = Captain::ToolCatalog.custom_tools_for(@assistant)
    tools = tools.select { |tool| Array(scenario.tools).include?(tool.slug) } if scenario
    tools.map { |tool| Captain::Tools::CustomHttpTool.new(tool, tracker: @tracker) }
  end

  def mcp_tools
    @assistant.mcp_servers.enabled.where(status: 'active').includes(:mcp_tools).flat_map do |server|
      server.mcp_tools.select(&:runtime_ready?).map do |mcp_tool|
        Captain::Tools::McpTool.new(mcp_tool, tracker: @tracker)
      end
    end
  end

  def scenario_tools
    scenarios = @assistant.scenarios.enabled.order(:id).to_a
    scenarios = filter_playground_scenarios(scenarios) if playground?
    scenarios.concat(temporary_scenarios) if playground?
    scenarios.map { |scenario| Captain::Tools::ScenarioHandoffTool.new(scenario, runner: @runner, tracker: @tracker) }
  end

  def filter_playground_scenarios(scenarios)
    return scenarios unless playground_config.key?('scenario_ids')

    ids = Array(playground_config['scenario_ids']).map(&:to_i)
    scenarios.select { |scenario| ids.include?(scenario.id) }
  end

  def temporary_scenarios
    Array(playground_config['temporary_scenarios']).each_with_index.filter_map do |attrs, index|
      values = attrs.respond_to?(:to_h) ? attrs.to_h.stringify_keys : {}
      next if values['title'].blank?

      build_temporary_scenario(values, index)
    end
  end

  def build_temporary_scenario(values, index)
    scenario = Captain::Scenario.new(
      account: @assistant.account,
      assistant: @assistant,
      title: values['title'],
      description: values['description'].to_s,
      instruction: values['instruction'].to_s,
      tools: []
    )
    scenario.define_singleton_method(:agent_name) do
      slug = title.to_s.parameterize(separator: '_').truncate(40, omission: '').presence || 'scenario'
      "playground_scenario_#{index}_#{slug}"
    end
    scenario
  end

  def playground?
    @source.to_s == 'playground'
  end

  def playground_config
    return {} unless playground?

    @playground_config.respond_to?(:to_h) ? @playground_config.to_h.stringify_keys : {}
  end
end
