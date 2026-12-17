class Captain::Assistant::ConversationFaqService
  GENERATION_FEATURE = 'conversation_faq_generation'.freeze
  REPLY_SENDER_TYPES = %w[User Captain::Assistant].freeze
  DEFAULT_LANGUAGE = 'en'.freeze
  MESSAGE_LIMIT = 40
  MAX_TRANSCRIPT_CHARS = 12_000

  def initialize(conversation:)
    @conversation = conversation
    @assistant = conversation.inbox&.captain_assistant
    @account = conversation.account
  end

  def perform
    return empty_stats unless processable?

    stats = empty_stats
    candidates.each do |candidate|
      outcome = match_candidate(candidate)
      stats[outcome] += 1 if stats.key?(outcome)
    end
    stats
  end

  private

  def empty_stats
    { created: 0, attached: 0, discarded: 0 }
  end

  def processable?
    @assistant.present? &&
      substantive_conversation? &&
      transcript.present?
  end

  def substantive_conversation?
    public_messages.where(message_type: :incoming).where.not(content: [nil, '']).exists? &&
      public_messages.where(message_type: :outgoing, sender_type: REPLY_SENDER_TYPES)
                     .where.not(content: [nil, '']).exists?
  end

  def public_messages
    @conversation.messages.where(private: false)
  end

  def transcript
    @transcript ||= build_transcript
  end

  def build_transcript
    remaining = MAX_TRANSCRIPT_CHARS
    lines = []
    recent_messages.reverse_each do |message|
      content = message.content.to_s.strip
      next if content.blank? || remaining <= 0

      content = content[0, remaining]
      line = "#{message.incoming? ? 'Customer' : 'Support'}: #{content}"
      lines.unshift(line)
      remaining -= line.length
    end
    lines.join("\n")
  end

  def recent_messages
    public_messages
      .where(message_type: [:incoming, :outgoing])
      .reorder(created_at: :desc, id: :desc)
      .limit(MESSAGE_LIMIT)
      .to_a
      .reverse
  end

  def candidates
    @candidates ||= parse_candidates(request_candidates)
  end

  def request_candidates
    model = Llm::FeatureRouter.resolve(feature: GENERATION_FEATURE, account: @account)[:model]
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, model)
      chat.ask(user_prompt).content.to_s
    end
  end

  def build_chat(context, model)
    options = Captain::ResponsesConfig.options(model: model, temperature: nil, feature: GENERATION_FEATURE)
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
      You extract reusable FAQ entries from a resolved customer support conversation.
      Only include questions the customer actually asked that were clearly and completely resolved in the conversation.
      Skip greetings, small talk, unresolved issues, and internal notes.
      Return only a strict JSON array of objects: [{"question": "...", "answer": "...", "language": "..."}].
      Each answer must rely only on the conversation and never invent details.
      Use the conversation language code for "language" (for example "en", "es", "pt_BR").
      Return an empty JSON array when there is nothing useful to extract.
    PROMPT
  end

  def user_prompt
    "Conversation transcript:\n#{transcript}"
  end

  def parse_candidates(raw)
    text = strip_code_fence(raw.to_s)
    parsed = parse_array(text) || parse_array(extract_array(text))
    unless parsed.is_a?(Array)
      Rails.logger.warn("Failed to parse conversation FAQ response: #{raw.to_s.truncate(200)}")
      return []
    end

    parsed.filter_map { |item| normalize_candidate(item) }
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

  def normalize_candidate(item)
    return unless item.is_a?(Hash)

    question = candidate_field(item, :question)
    answer = candidate_field(item, :answer)
    return if question.blank? || answer.blank?

    {
      question: question.to_s.strip,
      answer: answer.to_s.strip,
      language: normalize_language(candidate_field(item, :language))
    }
  end

  def candidate_field(item, key)
    item[key.to_s] || item[key]
  end

  def normalize_language(language)
    language.to_s.strip.presence || DEFAULT_LANGUAGE
  end

  def match_candidate(candidate)
    embedding = embedding_for(candidate)
    Captain::Assistant::FaqMatchingService.new(
      assistant: @assistant,
      conversation: @conversation,
      candidate: candidate,
      embedding: embedding
    ).perform
  end

  def embedding_for(candidate)
    Captain::Llm::EmbeddingService.new.call("#{candidate[:question]}: #{candidate[:answer]}")
  end
end
