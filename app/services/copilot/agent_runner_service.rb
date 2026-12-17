class Copilot::AgentRunnerService
  FEATURE = 'copilot'.freeze
  AGENT_NAME = 'copilot'.freeze
  FAQ_TOP_K = 10

  def initialize(run:)
    @run = run
    @thread = run.copilot_thread
    @account = run.account
    @assistant = @thread.assistant || @account.captain_assistants.ordered.first
    @context_builder = Copilot::ContextBuilder.new(run: run)
    @conversation = @context_builder.conversation
  end

  def perform
    return if stopped?

    @run.update!(status: 'processing')
    return if stopped?

    history = @context_builder.history
    raw = ask_llm(history)
    return if stopped?

    result = Copilot::ResponseParser.new(raw: raw).parse
    finish(result, raw, history)
  end

  private

  def stopped?
    @run.reload.stopped?
  end

  def ask_llm(history)
    model = Llm::FeatureRouter.resolve(feature: FEATURE, account: @account)[:model]
    @model = model
    @tracker = Captain::Assistant::RunTracker.new(agent_name: AGENT_NAME)
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, model)
      add_history(chat, history)
      chat.ask(history.last[:content].to_s).content.to_s
    end
  end

  def build_chat(context, model)
    options = Captain::ResponsesConfig.options(model: model, temperature: nil, feature: FEATURE)
    chat = context.chat(model: model, **options.slice(:protocol))
    chat.with_thinking(**options[:thinking]) if options[:thinking]
    chat.with_temperature(options[:temperature]) if options[:temperature]
    chat.with_instructions(system_prompt)
    chat.with_tools(*tools) if tools.any?
    chat
  end

  def add_history(chat, history)
    history[0...-1].each do |message|
      chat.add_message(role: message[:role].to_sym, content: message[:content])
    end
  end

  def system_prompt
    Copilot::PromptBuilder.new(assistant: @assistant, account: @account, conversation: @conversation).perform
  end

  def tools
    @tools ||= begin
      list = []
      list << Captain::Tools::FaqLookupTool.new(@assistant, tracker: @tracker, top_k: FAQ_TOP_K) if @assistant.present?
      api_key = ENV.fetch('BRAVE_API_KEY', nil).presence
      list << Copilot::Tools::WebSearchTool.new(api_key: api_key, tracker: @tracker) if api_key
      list
    end
  end

  def finish(result, raw, history)
    content = result.content.to_s
    proposal = build_proposal(result)
    if proposal
      finalize_approval(proposal, content, raw, history)
    else
      finalize_answer(content, raw, history)
    end
  end

  def build_proposal(result)
    return unless result.action.present? && @conversation.present?

    proposal = Copilot::ActionProposal.new(
      action: result.action[:action],
      params: result.action[:params],
      content: result.content,
      conversation: @conversation,
      account: @account
    )
    proposal if proposal.valid?
  end

  def finalize_answer(content, raw, history)
    @tracker.record_final_response(content)
    @run.update!(status: 'completed', transcript: build_transcript(content, raw, history))
    message = @run.message
    message.update!(message: message.message.to_h.merge('content' => content, 'status' => 'completed'))
  end

  def finalize_approval(proposal, content, raw, history)
    approval = proposal.to_h
    @tracker.record_final_response(content)
    @run.update!(
      status: 'awaiting_approval',
      transcript: build_transcript(content, raw, history),
      context: (@run.context || {}).merge('suggested_action' => { 'action' => approval['action'], 'params' => approval['params'] })
    )
    message = @run.message
    message.update!(
      message_type: :assistant_approval,
      message: {
        'run_id' => @run.id, 'content' => content, 'role' => 'assistant',
        'status' => 'awaiting_approval', 'approval' => approval
      }
    )
  end

  def build_transcript(content, raw, history)
    {
      'model' => @model,
      'history' => history,
      'tool_calls' => @tracker.run_context,
      'raw_response' => raw,
      'response' => content,
      'content' => content
    }
  end

  def llm_credential
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || LlmConstants::OPENAI_API_ENDPOINT
    {
      api_key: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      api_base: "#{endpoint.chomp('/')}/v1"
    }
  end
end
