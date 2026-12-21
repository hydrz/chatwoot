require 'base64'
require 'stringio'

class Whatsapp::LinkedDevice::IncomingMessageService < Whatsapp::IncomingMessageBaseService
  EVENT_MESSAGES_UPSERT = 'messages.upsert'.freeze
  EVENT_MESSAGES_UPDATE = 'messages.update'.freeze
  EVENT_CONNECTION_UPDATE = 'connection.update'.freeze

  def perform
    case event_name
    when EVENT_MESSAGES_UPSERT
      super
    when EVENT_MESSAGES_UPDATE
      Whatsapp::LinkedDevice::MessagesUpdateHandler.new(inbox: inbox, payload: payload).perform
    when EVENT_CONNECTION_UPDATE
      Whatsapp::LinkedDevice::ConnectionUpdateHandler.new(inbox: inbox, data: event_data_hash).perform
    else
      log_ignored("unsupported event #{event_name}")
    end
  end

  private

  def payload
    @payload ||= params.to_h.with_indifferent_access
  end

  def event_name
    payload[:event].presence || EVENT_MESSAGES_UPSERT
  end

  def event_data
    payload[:data].presence || payload
  end

  def event_data_hash
    data = event_data
    data = data.first if data.is_a?(Array)
    data.is_a?(Hash) ? data.with_indifferent_access : ActiveSupport::HashWithIndifferentAccess.new
  end

  def processed_params
    @processed_params ||= upsert_payload[:params] || ActiveSupport::HashWithIndifferentAccess.new
  end

  def upsert_payload
    @upsert_payload ||= Whatsapp::LinkedDevice::MessageNormalizer.new(data: event_data).normalize || {}
  end

  def set_contact
    super
    store_whatsapp_lid if @contact.present?
  end

  def update_contact_with_profile_name(_contact_params)
    nil
  end

  def store_whatsapp_lid
    lid = upsert_payload[:whatsapp_lid]
    return if lid.blank?

    attributes = @contact.additional_attributes.to_h
    return if attributes['whatsapp_lid'] == lid

    @contact.update!(additional_attributes: attributes.merge('whatsapp_lid' => lid))
  end

  def find_message_by_source_id(source_id)
    return if source_id.blank?

    inbox.messages.find_by(source_id: source_id.to_s)
  end

  def download_attachment_file(attachment_payload)
    encoded = attachment_payload[:base64].to_s
    fallback_mime_type = nil
    if encoded.blank?
      gateway_media = fetch_media_base64_from_gateway
      return if gateway_media.blank?

      encoded = gateway_media[:base64].to_s
      fallback_mime_type = gateway_media[:mimetype]
    end

    build_attachment_io(encoded, attachment_payload, fallback_mime_type)
  rescue StandardError => e
    log_ignored("invalid base64 for #{message_type} message key=#{messages_data.first[:id]}: #{e.message}")
    nil
  end

  def fetch_media_base64_from_gateway
    instance_name = gateway_instance_name
    return log_missing_base64 if instance_name.blank?

    response = Whatsapp::Gateway::Client.new.get_media_base64(instance_name, event_data_hash)
    extract_gateway_media(response) || log_missing_base64
  rescue StandardError => e
    log_ignored("failed to download media for #{message_type} message key=#{messages_data.first[:id]}: #{e.message}")
    nil
  end

  def gateway_instance_name
    inbox.channel&.provider_connection&.dig('gateway_instance')
  end

  def extract_gateway_media(response)
    encoded = response['base64'].presence || response[:base64].presence
    return if encoded.blank?

    { base64: encoded, mimetype: response['mimetype'].presence || response[:mimetype].presence }
  end

  def log_missing_base64
    log_ignored("missing base64 for #{message_type} message key=#{messages_data.first[:id]}")
    nil
  end

  def build_attachment_io(encoded, attachment_payload, fallback_mime_type = nil)
    decoded = Base64.decode64(encoded.sub(/\Adata:[^,]*,/, ''))
    io = StringIO.new(decoded)
    filename = attachment_payload[:filename].to_s
    mime_type = attachment_payload[:mime_type].presence || fallback_mime_type.presence || 'application/octet-stream'
    io.define_singleton_method(:original_filename) { filename }
    io.define_singleton_method(:content_type) { mime_type }
    io
  end

  def log_ignored(reason)
    Rails.logger.info("[WHATSAPP_LINKED_DEVICE] Ignored #{reason}")
  end
end
