class Captain::Llm::ChatClient
  def self.ask(feature:, account:, instructions:, prompt:)
    model = Llm::FeatureRouter.resolve(feature: feature, account: account)[:model]
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      options = Captain::ResponsesConfig.options(model: model, temperature: nil, feature: feature)
      chat = context.chat(model: model, **options.slice(:protocol))
      chat.with_thinking(**options[:thinking]) if options[:thinking]
      chat.with_temperature(options[:temperature]) if options[:temperature]
      chat.with_instructions(instructions)
      chat.ask(prompt).content.to_s
    end
  end

  def self.llm_credential
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || LlmConstants::OPENAI_API_ENDPOINT
    {
      api_key: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      api_base: "#{endpoint.chomp('/')}/v1"
    }
  end

  private_class_method :llm_credential
end
