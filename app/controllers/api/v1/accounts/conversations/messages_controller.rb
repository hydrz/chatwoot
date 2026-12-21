class Api::V1::Accounts::Conversations::MessagesController < Api::V1::Accounts::Conversations::BaseController
  TRANSLATABLE_CONTENT_TYPES = %w[text incoming_email].freeze

  before_action :ensure_api_inbox, only: :update

  def index
    @messages = message_finder.perform
  end

  def create
    user = Current.user || @resource
    mb = Messages::MessageBuilder.new(user, @conversation, message_params)
    @message = mb.perform
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def update
    Messages::StatusUpdateService.new(message, permitted_params[:status], permitted_params[:external_error]).perform
    @message = message
  end

  def destroy
    ActiveRecord::Base.transaction do
      # keeps the forward marker so replies to a deleted forward stay out of this conversation
      message.update!(content: I18n.t('conversations.messages.deleted'), content_type: :text,
                      content_attributes: message.content_attributes.slice('forwarded_message_id').merge(deleted: true))
      message.attachments.destroy_all
    end
  end

  def retry
    return if message.blank?

    ::SendReplyJob.perform_later(message.id) if claim_message_retry
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def translate
    return head :ok if already_translated_content_available?
    return render_unsupported_language_error if unsupported_target_language?

    translated_content = translate_message
    return render_translation_failed_error if translation_failed?(translated_content)

    persist_translation(translated_content) if translated_content.present?

    render json: { content: translated_content }
  rescue Integrations::GoogleTranslate::Client::InvalidCredentials => e
    render_could_not_create_error(e.message)
  rescue Google::Cloud::Error => e
    # `details` carries the clean human message; `message` includes gRPC debug noise
    render_could_not_create_error(e.details.presence || e.message)
  end

  def translate_draft
    content = params[:content].to_s
    return render_could_not_create_error(I18n.t('errors.messages.translation.content_blank')) if content.blank?
    return render_could_not_create_error(I18n.t('errors.messages.translation.target_language_blank')) if permitted_params[:target_language].blank?
    return render_unsupported_language_error if unsupported_target_language?

    translated_content = translate_draft_content(content)
    return render_could_not_create_error(I18n.t('errors.messages.translation.failed')) if translated_content.blank?

    render json: { translated_content: translated_content, source_language: nil }
  rescue Integrations::GoogleTranslate::Client::InvalidCredentials => e
    render_could_not_create_error(e.message)
  rescue Google::Cloud::Error => e
    render_could_not_create_error(e.details.presence || e.message)
  end

  def auto_translate
    return head :forbidden unless auto_translate_available?

    target_language = auto_translate_target_language
    return render_unsupported_language_error if target_language.blank?
    return head :ok if same_language_as_conversation?(target_language)

    translate_auto_messages(target_language)
    head :ok
  end

  private

  def auto_translate_available?
    Current.account.auto_translate == true &&
      Current.account.translation_provider == 'google_translate' &&
      google_translate_hook&.enabled?
  end

  def google_translate_hook
    @google_translate_hook ||= Current.account.hooks.find_by(app_id: 'google_translate')
  end

  def auto_translate_target_language
    locale = Current.user.ui_settings['locale'].presence || Current.account.locale || 'en'
    Integrations::GoogleTranslate::LanguageNormalizer.normalize(locale)
  end

  def same_language_as_conversation?(target_language)
    conversation_language = @conversation.additional_attributes['conversation_language'].to_s
    conversation_language.split(/[-_]/).first == target_language.split(/[-_]/).first
  end

  def translate_auto_messages(target_language)
    processor = Integrations::GoogleTranslate::ProcessorService.new(hook: google_translate_hook)
    @conversation.messages.where(id: Array(params[:message_ids])).find_each do |message|
      translate_message_record(message, target_language, processor)
    end
  end

  def translate_message_record(message, target_language, processor)
    return unless translatable_for_auto?(message, target_language)

    translated_content = processor.translate_message(message, target_language)
    return if translated_content.blank?

    translations = message.translations.to_h.merge(target_language => translated_content)
    message.update!(translations: translations, translation_provider: 'google_translate')
  rescue StandardError => e
    Rails.logger.error("Auto translate failed for message #{message.id}: #{e.class}: #{e.message}")
  end

  def translatable_for_auto?(message, target_language)
    message.incoming? && message.content.present? &&
      TRANSLATABLE_CONTENT_TYPES.include?(message.content_type) &&
      message.translations.to_h[target_language].blank?
  end

  def message_params
    return params if params[:translations].blank?

    params.merge(translation_provider: translation_provider)
  end

  def translation_provider
    'google_translate'
  end

  def build_draft_message(content)
    @conversation.messages.build(
      account_id: @conversation.account_id,
      inbox_id: @conversation.inbox_id,
      content: content,
      content_attributes: {}
    )
  end

  def translate_message
    hook = Current.account.hooks.find_by(app_id: 'google_translate')
    Integrations::GoogleTranslate::ProcessorService.new(hook: hook).translate_message(message, normalized_target_language) if hook
  end

  def message
    @message ||= @conversation.messages.find(permitted_params[:id])
  end

  def message_finder
    @message_finder ||= MessageFinder.new(@conversation, params)
  end

  def claim_message_retry
    message.with_lock do
      next false unless message.failed?

      Messages::StatusUpdateService.new(message, 'sent').perform
      clear_source_id unless @conversation.inbox.api? || @conversation.inbox.web_widget?
      true
    end
  end

  def clear_source_id
    Rails.logger.info "Cleared older source ID #{message.source_id} for message #{message.id}" if message.source_id.present?
    message.update!(source_id: nil)
  end

  def permitted_params
    params.permit(:id, :content, :target_language, :status, :external_error)
  end

  def already_translated_content_available?
    message.translations.present? && message.translations[normalized_target_language].present?
  end

  def normalized_target_language
    target_language = permitted_params[:target_language].to_s
    return target_language if translation_provider == 'captain'

    Integrations::GoogleTranslate::LanguageNormalizer.normalize(target_language)
  end

  def unsupported_target_language?
    translation_provider != 'captain' && normalized_target_language.blank?
  end

  def render_unsupported_language_error
    render_could_not_create_error(I18n.t('errors.messages.translation.unsupported_language'))
  end

  def render_translation_failed_error
    render_could_not_create_error(I18n.t('errors.messages.translation.failed'))
  end

  def translation_failed?(translated_content)
    translated_content.blank? && translation_provider != 'captain'
  end

  def translate_draft_content(content)
    @message = build_draft_message(content)
    translate_message
  end

  def persist_translation(translated_content)
    translations = { normalized_target_language => translated_content }
    translations = message.translations.merge!(translations) if message.translations.present?
    message.update!(translations: translations, translation_provider: translation_provider)
  end

  # API inbox check
  def ensure_api_inbox
    # Only API inboxes can update messages
    render json: { error: 'Message status update is only allowed for API inboxes' }, status: :forbidden unless @conversation.inbox.api?
  end
end

Api::V1::Accounts::Conversations::MessagesController.prepend_mod_with('Api::V1::Accounts::Conversations::MessagesController')
