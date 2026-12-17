class Captain::Assistant::FaqMatchingService
  MATCHING_FEATURE = 'conversation_faq_matching'.freeze
  MAX_DISTANCE = 0.3
  NEIGHBOR_LIMIT = 5

  def initialize(assistant:, conversation:, candidate:, embedding:)
    @assistant = assistant
    @conversation = conversation
    @candidate = candidate
    @embedding = embedding
  end

  def perform
    open_match = find_match(open_suggestions)
    return attach_to_open_suggestion(open_match) if open_match

    dismissed_match = find_match(dismissed_suggestions)
    return discard_against_suggestion(dismissed_match) if dismissed_match

    faq_match = find_match(approved_faqs)
    return discard_against_faq(faq_match) if faq_match

    create_suggestion
  end

  private

  def open_suggestions
    Captain::FaqSuggestion.open.search(@assistant, @embedding, language: @candidate[:language], limit: NEIGHBOR_LIMIT)
  end

  def dismissed_suggestions
    Captain::FaqSuggestion.dismissed.search(@assistant, @embedding, language: @candidate[:language], limit: NEIGHBOR_LIMIT)
  end

  def approved_faqs
    Captain::AssistantResponse.search(@assistant, @embedding, limit: NEIGHBOR_LIMIT)
  end

  def find_match(relation)
    near_matches(relation).find { |record| same_question?(record.question) }
  end

  def near_matches(relation)
    relation.to_a.select { |record| record.neighbor_distance.to_f <= MAX_DISTANCE }
  end

  def same_question?(existing_question)
    parse_same(request_matching(existing_question))
  end

  def request_matching(existing_question)
    model = Llm::FeatureRouter.resolve(feature: MATCHING_FEATURE, account: @assistant.account)[:model]
    credential = llm_credential
    Llm::Config.with_api_key(credential[:api_key], api_base: credential[:api_base]) do |context|
      chat = build_chat(context, model)
      chat.ask(matching_prompt(existing_question)).content.to_s
    end
  end

  def build_chat(context, model)
    options = Captain::ResponsesConfig.options(model: model, temperature: nil, feature: MATCHING_FEATURE)
    chat = context.chat(model: model, **options.slice(:protocol))
    chat.with_thinking(**options[:thinking]) if options[:thinking]
    chat.with_temperature(options[:temperature]) if options[:temperature]
    chat.with_instructions(matching_system_prompt)
  end

  def llm_credential
    endpoint = InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_ENDPOINT')&.value.presence || LlmConstants::OPENAI_API_ENDPOINT
    {
      api_key: InstallationConfig.find_by(name: 'CAPTAIN_OPEN_AI_API_KEY')&.value,
      api_base: "#{endpoint.chomp('/')}/v1"
    }
  end

  def matching_system_prompt
    <<~PROMPT.strip
      You compare two customer support questions.
      Decide whether the candidate question and the existing question are asking the same thing,
      even when they are worded differently.
      Return only a strict JSON object: {"same": true} or {"same": false}.
    PROMPT
  end

  def matching_prompt(existing_question)
    "Candidate question: #{@candidate[:question]}\nExisting question: #{existing_question}"
  end

  def parse_same(raw)
    text = strip_code_fence(raw.to_s)
    parsed = parse_object(text) || parse_object(extract_object(text))
    unless parsed.is_a?(Hash)
      Rails.logger.warn("Failed to parse conversation FAQ matching response: #{raw.to_s.truncate(200)}")
      return false
    end

    value = parsed.key?('same') ? parsed['same'] : parsed[:same]
    value == true || value.to_s.strip.casecmp?('true')
  end

  def parse_object(json)
    JSON.parse(json.to_s)
  rescue JSON::ParserError
    nil
  end

  def extract_object(text)
    start_index = text.index('{')
    end_index = text.rindex('}')
    text[start_index..end_index] if start_index && end_index && end_index >= start_index
  end

  def strip_code_fence(text)
    text.strip.sub(/\A```(?:json)?\s*/i, '').sub(/\s*```\z/, '').strip
  end

  def attach_to_open_suggestion(suggestion)
    attached = false
    Captain::FaqObservation.transaction do
      unless observation_exists?(suggestion)
        create_observation!(suggestion, :attached)
        suggestion.update!(source_count: suggestion.source_count + 1)
        attached = true
      end
    end
    attached ? :attached : :duplicate
  rescue ActiveRecord::RecordNotUnique
    :duplicate
  end

  def discard_against_suggestion(suggestion)
    return :discarded if observation_exists?(suggestion)

    create_observation!(suggestion, :discarded)
    :discarded
  rescue ActiveRecord::RecordNotUnique
    :discarded
  end

  def discard_against_faq(_faq)
    create_observation!(nil, :discarded)
    :discarded
  end

  def create_suggestion
    Captain::FaqSuggestion.transaction do
      suggestion = Captain::FaqSuggestion.create!(
        account: @assistant.account,
        assistant: @assistant,
        question: @candidate[:question],
        answer: @candidate[:answer],
        language: @candidate[:language],
        embedding: @embedding,
        status: :open,
        source_count: 1
      )
      create_observation!(suggestion, :attached)
    end
    :created
  end

  def observation_exists?(suggestion)
    return false unless suggestion

    Captain::FaqObservation.exists?(conversation_id: @conversation.id, faq_suggestion_id: suggestion.id)
  end

  def create_observation!(suggestion, status)
    Captain::FaqObservation.create!(
      account: @conversation.account,
      conversation: @conversation,
      faq_suggestion: suggestion,
      generated_question: @candidate[:question],
      generated_answer: @candidate[:answer],
      language: @candidate[:language],
      status: status
    )
  end
end
