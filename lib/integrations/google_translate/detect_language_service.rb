class Integrations::GoogleTranslate::DetectLanguageService
  LOCKED_SAMPLE_LENGTH = 50

  pattr_initialize [:hook!, :message!]

  def perform
    return unless valid_message?
    return if locked_language?

    text = message.content[0...1500]
    response = client.detect_language(
      content: text,
      parent: "projects/#{hook.settings['project_id']}"
    )

    update_conversation(response, text.length)
  end

  private

  def valid_message?
    message.incoming? && message.content.present?
  end

  def locked_language?
    return false if conversation_language.blank?

    return true if conversation_language_sample_length >= LOCKED_SAMPLE_LENGTH

    message.content.length <= conversation_language_sample_length
  end

  def conversation
    @conversation ||= message.conversation
  end

  def conversation_language
    conversation.additional_attributes['conversation_language']
  end

  def conversation_language_sample_length
    conversation.additional_attributes['conversation_language_sample_length'].to_i
  end

  def update_conversation(response, sample_length)
    return if response&.languages.blank?

    conversation_language = response.languages.first.language_code
    additional_attributes = conversation.additional_attributes.merge(
      {
        conversation_language: conversation_language,
        conversation_language_sample_length: sample_length
      }
    )
    conversation.update!(additional_attributes: additional_attributes)
  end

  def client
    @client ||= Integrations::GoogleTranslate::Client.build(hook.settings)
  end
end

Integrations::GoogleTranslate::DetectLanguageService.prepend_mod_with('Integrations::GoogleTranslate::DetectLanguageService')
