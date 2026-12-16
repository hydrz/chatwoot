class Captain::Assistant::AgentRunnerService
  def initialize(assistant:, conversation:)
    @assistant = assistant
    @conversation = conversation
  end

  def perform
    generate_response
  end

  def generate_response(message_history: nil)
    history = message_history || build_message_history
    return '' if history.blank?

    model = resolve_model
    run_chat(model: model, history: history)
  end

  private

  def resolve_model
    Llm::FeatureRouter.resolve(feature: 'assistant', account: @assistant.account)[:model]
  end

  def run_chat(model:, history:)
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, model)
      add_history(chat, history)
      chat.ask(history.last[:content].to_s).content
    end
  end

  def build_chat(context, model)
    options = Captain::ResponsesConfig.options(model: model, temperature: @assistant.temperature, feature: 'assistant')
    chat = context.chat(model: model, **options.slice(:protocol))
    chat.with_thinking(**options[:thinking]) if options[:thinking]
    chat.with_temperature(options[:temperature]) if options[:temperature]
    chat.with_instructions(system_prompt)
    chat.with_tools(*tools)
  end

  def add_history(chat, history)
    history[0...-1].each do |message|
      chat.add_message(role: message[:role].to_sym, content: message[:content])
    end
  end

  def tools
    [
      Captain::Tools::FaqLookupTool.new(@assistant),
      Captain::Tools::HandoffTool.new(@assistant, conversation: @conversation)
    ]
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

  def system_prompt
    <<~PROMPT.strip
      You are #{@assistant.name}, an AI customer support assistant for #{@assistant.product_name.presence || 'this product'}.
      #{@assistant.description}
      #{@assistant.instructions.presence}

      Use the faq_lookup tool to search the knowledge base before answering.
      Only answer using information returned by faq_lookup.
      If no relevant FAQ is found, call the handoff tool to transfer the conversation to a human agent.
      Never guess or invent an answer. Keep replies concise and polite.
    PROMPT
  end
end
