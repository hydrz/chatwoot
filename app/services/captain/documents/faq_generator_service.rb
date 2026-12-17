class Captain::Documents::FaqGeneratorService
  MAX_FAQS = 50
  DEFAULT_FEATURE = 'document_faq_generation'.freeze

  def initialize(content:, account:, feature: DEFAULT_FEATURE)
    @content = content.to_s
    @account = account
    @feature = feature
  end

  def perform
    return [] if @content.blank?

    parse_faqs(request_faqs).first(MAX_FAQS)
  end

  private

  def request_faqs
    model = Llm::FeatureRouter.resolve(feature: @feature, account: @account)[:model]
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, model)
      chat.ask(user_prompt).content.to_s
    end
  end

  def build_chat(context, model)
    options = Captain::ResponsesConfig.options(model: model, temperature: nil, feature: @feature)
    chat = context.chat(model: model, **options.slice(:protocol))
    chat.with_thinking(**options[:thinking]) if options[:thinking]
    chat.with_temperature(options[:temperature]) if options[:temperature]
    chat.with_instructions(system_prompt)
  end

  def llm_credential
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || LlmConstants::OPENAI_API_ENDPOINT
    {
      api_key: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      api_base: "#{endpoint.chomp('/')}/v1"
    }
  end

  def system_prompt
    <<~PROMPT.strip
      You write FAQ entries from a single source document.
      Return only a strict JSON array of objects: [{"question": "...", "answer": "..."}].
      Questions must cover the key information in the document.
      Answers must rely only on the document content and never invent details.
      Write in the same language as the document.
      Return at most #{MAX_FAQS} items.
    PROMPT
  end

  def user_prompt
    "Document content:\n#{@content}"
  end

  def parse_faqs(raw)
    text = strip_code_fence(raw.to_s)
    parsed = parse_array(text) || parse_array(extract_array(text))
    unless parsed.is_a?(Array)
      Rails.logger.warn("Failed to parse document FAQ response: #{raw.to_s.truncate(200)}")
      return []
    end

    parsed.filter_map { |item| normalize_faq(item) }
  end

  def parse_array(json)
    JSON.parse(json.to_s)
  rescue JSON::ParserError
    nil
  end

  def extract_array(text)
    start_index = text.index('[')
    end_index = text.rindex(']')
    text[start_index..end_index] if start_index && end_index && end_index >= start_index
  end

  def strip_code_fence(text)
    text.strip.sub(/\A```(?:json)?\s*/i, '').sub(/\s*```\z/, '').strip
  end

  def normalize_faq(item)
    return unless item.is_a?(Hash)

    question = item['question'] || item[:question]
    answer = item['answer'] || item[:answer]
    return if question.blank? || answer.blank?

    { question: question.to_s.strip, answer: answer.to_s.strip }
  end
end
