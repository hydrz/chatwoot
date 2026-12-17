class Captain::ContactNotesService
  FEATURE = 'assistant'.freeze

  def initialize(conversation:, assistant: nil)
    @conversation = conversation
    @assistant = assistant || conversation.inbox&.captain_assistant
  end

  def perform
    return if contact.blank? || transcript.blank?

    raw = Captain::Llm::ChatClient.ask(
      feature: FEATURE,
      account: @conversation.account,
      instructions: system_prompt,
      prompt: user_prompt
    )
    content = normalize_content(raw)
    return if content.blank?

    Note.create!(
      account: @conversation.account,
      contact: contact,
      user: note_author,
      content: content
    )
  end

  private

  def contact
    @conversation.contact
  end

  def note_author
    Current.user if Current.user.is_a?(User)
  end

  def system_prompt
    <<~PROMPT.strip
      You extract durable facts about a customer contact from a resolved support conversation.
      Write short, factual notes about the contact that would help a support agent in future conversations,
      such as preferences, account details, or recurring issues.
      Do not include temporary details or information about the assistant.
      Return only the note text, with no preamble. Return NONE when there is nothing worth remembering.
    PROMPT
  end

  def user_prompt
    "Conversation transcript:\n#{transcript}"
  end

  def transcript
    entries = Captain::ConversationTranscript.new(conversation: @conversation).messages
    entries.map do |entry|
      "#{entry[:sender] == 'customer' ? 'Customer' : 'Support'}: #{entry[:text]}"
    end.join("\n")
  end

  def normalize_content(raw)
    text = raw.to_s.strip
    return if text.blank?

    parsed = parse_structured(text)
    text = structured_content(parsed) unless parsed.nil?
    return if text.blank?

    cleaned = text.strip
    return if no_content?(cleaned)

    cleaned
  end

  def parse_structured(text)
    return unless text.start_with?('[', '{')

    Captain::Llm::JsonParser.parse_array(text) || Captain::Llm::JsonParser.parse_object(text)
  end

  def structured_content(parsed)
    case parsed
    when Array
      array_content(parsed)
    when Hash
      hash_content(parsed)
    else
      parsed.to_s
    end
  end

  def array_content(parsed)
    values = parsed.filter_map { |item| item.is_a?(Hash) ? item.values.first : item }
    values.map(&:to_s).map(&:strip).reject(&:blank?).join("\n")
  end

  def hash_content(parsed)
    value = parsed['note'] || parsed['content'] || parsed['facts']
    value.is_a?(Array) ? value.join("\n") : value.to_s
  end

  def no_content?(text)
    text.match?(/\A(none|no_content|nothing|no relevant (facts|notes|information).*)\z/i)
  end
end
