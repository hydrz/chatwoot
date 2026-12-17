class Captain::Assistant::AgentRunnerService
  MAX_RESPONSE_LENGTH = 10_000
  MAIN_AGENT_NAME = 'chatwoot_assistant'.freeze

  attr_reader :agent_session

  def initialize(assistant:, conversation:, source: 'conversation')
    @assistant = assistant
    @conversation = conversation
    @source = source
    @agent_session = nil
  end

  def perform
    generate_response
  end

  def generate_response(message_history: nil)
    history = message_history || build_message_history
    return '' if history.blank?

    @history = history
    @model = resolve_model
    @post_processor = Captain::Assistant::ReplyPostProcessor.new(assistant: @assistant, conversation: @conversation, model: @model)
    @tracker = Captain::Assistant::RunTracker.new(agent_name: MAIN_AGENT_NAME)
    content = generate_with_postprocessing
    @tracker.record_final_response(content)
    record_session
    content
  rescue StandardError => e
    @tracker&.record_final_action('error')
    record_session
    raise e
  end

  def delegate_to_scenario(scenario)
    @tracker.record_scenario_handoff(scenario)
    @delegated_response_set = true
    @delegated_response = run_scenario_chat(scenario)
  end

  private

  def resolve_model
    Llm::FeatureRouter.resolve(feature: 'assistant', account: @assistant.account)[:model]
  end

  def generate_with_postprocessing
    retried = false
    loop do
      reset_attempt_state
      @tracker = Captain::Assistant::RunTracker.new(agent_name: MAIN_AGENT_NAME)
      content = run_chat.to_s
      if @post_processor.leaked_tool_call?(content)
        return handle_persistent_leak if retried

        retried = true
        next
      end

      return finalize_reply(content)
    end
  end

  def handle_persistent_leak
    @post_processor.error_handoff(tracker: @tracker, reason: 'Tool call output leaked into the reply')
    @tracker.record_final_action('error')
    ''
  end

  def finalize_reply(content)
    content, error_handled = @post_processor.finalize(content, tracker: @tracker)
    @tracker.record_final_action(error_handled ? 'error' : @tracker.final_action)
    content
  end

  def reset_attempt_state
    @delegated_response = nil
    @delegated_response_set = false
  end

  def run_chat
    @delegated_response_set = false
    @delegated_response = nil
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, @model, instructions: system_prompt, tools: runner_tools)
      add_history(chat, @history)
      response = chat.ask(@history.last[:content].to_s).content
      @delegated_response_set ? @delegated_response : response
    end
  end

  def run_scenario_chat(scenario)
    credential = llm_credential
    instructions = "#{system_prompt(include_scenarios: false)}\n\n#{scenario.instruction}"
    tools = runner_tools(scenario: scenario, allow_scenarios: false)
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, @model, instructions: instructions, tools: tools)
      add_history(chat, @history)
      chat.ask(@history.last[:content].to_s).content.to_s
    end
  end

  def build_chat(context, model, instructions:, tools:)
    options = Captain::ResponsesConfig.options(model: model, temperature: @assistant.temperature, feature: 'assistant')
    chat = context.chat(model: model, **options.slice(:protocol))
    chat.with_thinking(**options[:thinking]) if options[:thinking]
    chat.with_temperature(options[:temperature]) if options[:temperature]
    chat.with_instructions(instructions)
    chat.with_tools(*tools)
  end

  def add_history(chat, history)
    history[0...-1].each do |message|
      chat.add_message(role: message[:role].to_sym, content: message[:content])
    end
  end

  def runner_tools(scenario: nil, allow_scenarios: true)
    tools = [
      Captain::Tools::FaqLookupTool.new(@assistant, tracker: @tracker),
      Captain::Tools::HandoffTool.new(@assistant, conversation: @conversation, tracker: @tracker)
    ]
    tools.concat(custom_tools(scenario: scenario))
    tools.concat(scenario_tools) if allow_scenarios && scenario.nil?
    tools
  end

  def custom_tools(scenario: nil)
    tools = Captain::ToolCatalog.custom_tools_for(@assistant)
    tools = tools.select { |tool| Array(scenario.tools).include?(tool.slug) } if scenario
    tools.map { |tool| Captain::Tools::CustomHttpTool.new(tool, tracker: @tracker) }
  end

  def scenario_tools
    @assistant.scenarios.enabled.order(:id).map do |scenario|
      Captain::Tools::ScenarioHandoffTool.new(scenario, runner: self, tracker: @tracker)
    end
  end

  def record_session
    @agent_session = Captain::Assistant::SessionRecorder.new(
      assistant: @assistant, conversation: @conversation, model: @model, tracker: @tracker
    ).perform
  end

  def llm_credential
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || LlmConstants::OPENAI_API_ENDPOINT
    {
      api_key: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      api_base: "#{endpoint.chomp('/')}/v1"
    }
  end

  def build_message_history
    Captain::Conversation::MessageHistoryBuilderService.new(conversation: @conversation).perform
  end

  def system_prompt(include_scenarios: true)
    Captain::Assistant::PromptBuilder.new(assistant: @assistant, include_scenarios: include_scenarios).perform
  end
end
