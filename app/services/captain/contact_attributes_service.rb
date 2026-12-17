class Captain::ContactAttributesService
  FEATURE = 'assistant'.freeze

  def initialize(conversation:, assistant: nil)
    @conversation = conversation
    @assistant = assistant || conversation.inbox&.captain_assistant
  end

  def perform
    return if contact.blank? || definitions.empty? || transcript.blank?

    raw = Captain::Llm::ChatClient.ask(
      feature: FEATURE,
      account: @conversation.account,
      instructions: system_prompt,
      prompt: user_prompt
    )
    attributes = extract_attributes(raw)
    return if attributes.empty?

    contact.update!(custom_attributes: (contact.custom_attributes || {}).merge(attributes))
  end

  private

  def contact
    @conversation.contact
  end

  def definitions
    @definitions ||= @conversation.account.custom_attribute_definitions
                                  .where(attribute_model: :contact_attribute)
                                  .order(:id)
                                  .to_a
  end

  def system_prompt
    definitions_list = definitions.map do |definition|
      "- #{definition.attribute_key} (#{definition.attribute_display_name}, #{definition.attribute_display_type})"
    end.join("\n")
    <<~PROMPT.strip
      You extract customer contact attributes from a support conversation.
      Only use the defined attributes below and only fill a key when the conversation clearly states its value.
      Return only a strict JSON object mapping attribute_key to value, for example {"company_size": "50"}.
      Omit attributes you are not confident about. Return {} when nothing can be extracted.

      Defined contact attributes:
      #{definitions_list}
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

  def extract_attributes(raw)
    parsed = Captain::Llm::JsonParser.parse_object(raw)
    return {} unless parsed.is_a?(Hash)

    attributes = parsed['attributes'] if parsed['attributes'].is_a?(Hash)
    parsed = attributes if attributes
    allowed_keys = definitions.map(&:attribute_key)
    parsed.each_with_object({}) do |(key, value), result|
      add_attribute(result, key, value, allowed_keys)
    end
  end

  def add_attribute(result, key, value, allowed_keys)
    key = key.to_s
    return unless allowed_keys.include?(key)
    return if blank_value?(value)

    result[key] = value
  end

  def blank_value?(value)
    value.nil? || value == 'null' || (value.is_a?(String) && value.strip.empty?)
  end
end
