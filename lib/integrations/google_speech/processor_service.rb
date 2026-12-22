class Integrations::GoogleSpeech::ProcessorService
  pattr_initialize [:hook!]

  AUDIO_FORMATS = {
    'audio/ogg' => { encoding: 'OGG_OPUS', sample_rate_hertz: 48_000 },
    'audio/mpeg' => { encoding: 'MP3' },
    'audio/mp4' => {},
    'audio/m4a' => {}
  }.freeze
  DEFAULT_LANGUAGE = 'en-US'.freeze
  ALTERNATIVE_LANGUAGES = %w[en-US zh-CN es-ES].freeze
  CLOUDFLARE = 'cloudflare'.freeze
  GOOGLE = 'google'.freeze
  GOOGLE_TRANSLATE = 'google_translate'.freeze

  def transcribe(message, audio, content_type:)
    mark_processing(message)

    result = transcribe_with_cloudflare(message, audio)
    unless result
      format = AUDIO_FORMATS[normalize_content_type(content_type)]
      return mark_unsupported(message) unless format

      result = transcribe_with_google(message, format, audio)
    end

    persist_transcription(message, result)
    translate_transcription(message)
  rescue StandardError => e
    log_failure(message, e)
    mark_failed(message)
  end

  private

  def transcribe_with_cloudflare(message, audio)
    response = Integrations::CloudflareSpeech::Client.new.recognize(
      audio_content: audio,
      language: cloudflare_language_hint(message)
    )
    text = response[:text].to_s.strip
    return nil if text.blank?

    {
      provider: CLOUDFLARE,
      text: text,
      language: Integrations::GoogleTranslate::LanguageNormalizer.normalize(response[:language])
    }
  rescue Integrations::CloudflareSpeech::Client::NotConfigured
    Rails.logger.info("Cloudflare Speech not configured for message #{message.id}; falling back to Google")
    nil
  rescue StandardError => e
    Rails.logger.error("Cloudflare Speech transcription failed for message #{message.id}: #{e.class}: #{e.message}")
    nil
  end

  def cloudflare_language_hint(message)
    conversation_language = message.conversation.additional_attributes['conversation_language']
    normalized = Integrations::GoogleTranslate::LanguageNormalizer.normalize(conversation_language)
    normalized&.split('-')&.first
  end

  def transcribe_with_google(message, format, audio)
    response = client.recognize(config: recognition_config(message, format), audio_content: audio)
    results = Array(parsed_response(response)['results'])
    {
      provider: GOOGLE,
      text: transcript_from(results),
      language: detected_language(results)
    }
  end

  def recognition_config(message, format)
    language = primary_language(message)
    config = {
      languageCode: language,
      alternativeLanguageCodes: alternative_languages(language)
    }
    config[:encoding] = format[:encoding] if format[:encoding]
    config[:sampleRateHertz] = format[:sample_rate_hertz] if format[:sample_rate_hertz]
    config
  end

  def primary_language(message)
    conversation_language = message.conversation.additional_attributes['conversation_language']
    Integrations::GoogleTranslate::LanguageNormalizer.normalize(conversation_language) || DEFAULT_LANGUAGE
  end

  def alternative_languages(primary_language)
    primary_base = primary_language.to_s.split(/[-_]/).first
    ALTERNATIVE_LANGUAGES.reject { |code| code.split('-').first == primary_base }.uniq
  end

  def persist_transcription(message, result)
    attributes = {
      'transcription' => result[:text],
      'transcription_status' => 'completed',
      'transcription_provider' => result[:provider]
    }
    language = result[:language]
    attributes['transcription_language'] = language if language.present?
    message.update!(content_attributes: merged_attributes(message, attributes))
  end

  def parsed_response(response)
    response.is_a?(Hash) ? response.with_indifferent_access : {}.with_indifferent_access
  end

  def transcript_from(results)
    results.filter_map { |result| best_alternative(result)&.dig('transcript').presence }.join(' ').strip
  end

  def best_alternative(result)
    Array(result['alternatives']).max_by { |alternative| alternative['confidence'].to_f }
  end

  def detected_language(results)
    results.filter_map { |result| result['languageCode'].presence || result['language_code'].presence }.first
  end

  def translate_transcription(message)
    text = message.content_attributes['transcription'].to_s
    return if text.blank? || !auto_translate_google?(message.account)

    target_language = translation_target_language(message)
    return if target_language.blank?

    translated = translate_text(text, target_language)
    return if translated.blank?

    store_translation(message, target_language, translated)
  rescue StandardError => e
    Rails.logger.error("Google Speech translation failed for message #{message.id}: #{e.class}: #{e.message}")
  end

  def translation_target_language(message)
    target_language = target_language_for(message.account)
    return if target_language.blank? || same_base_language?(source_language_for(message), target_language)

    target_language
  end

  def translate_text(text, target_language)
    Integrations::GoogleTranslate::ProcessorService.new(hook: hook).translate(text, target_language)
  end

  def store_translation(message, target_language, translated)
    translations = message.translations.to_h.merge(target_language => translated)
    message.update!(translations: translations, translation_provider: GOOGLE_TRANSLATE)
  end

  def auto_translate_google?(account)
    account.auto_translate == true && account.translation_provider == GOOGLE_TRANSLATE
  end

  def target_language_for(account)
    Integrations::GoogleTranslate::LanguageNormalizer.normalize(account.locale.presence || 'en')
  end

  def source_language_for(message)
    message.content_attributes['transcription_language'].presence ||
      message.conversation.additional_attributes['conversation_language']
  end

  def same_base_language?(source_language, target_language)
    return false if source_language.blank?

    source_language.to_s.split(/[-_]/).first == target_language.to_s.split(/[-_]/).first
  end

  def normalize_content_type(content_type)
    content_type.to_s.split(';').first.to_s.strip.downcase
  end

  def mark_processing(message)
    message.update!(content_attributes: merged_attributes(message, 'transcription_status' => 'processing'))
  end

  def mark_unsupported(message)
    message.update!(content_attributes: merged_attributes(message, 'transcription_status' => 'failed_unsupported'))
  end

  def mark_failed(message)
    message.update!(content_attributes: merged_attributes(message, 'transcription_status' => 'failed'))
  end

  def merged_attributes(message, updates)
    message.content_attributes.to_h.merge(updates)
  end

  def log_failure(message, error)
    Rails.logger.error("Google Speech transcription failed for message #{message.id}: #{error.class}: #{error.message}")
  end

  def client
    @client ||= Integrations::GoogleSpeech::Client.build(hook.settings)
  end
end
