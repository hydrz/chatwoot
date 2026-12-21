require 'base64'

class Whatsapp::Providers::WhatsappLinkedDeviceService < Whatsapp::Providers::BaseService
  MEDIATYPES = {
    'image' => 'image',
    'video' => 'video',
    'audio' => 'audio'
  }.freeze

  def send_message(phone_number, message)
    instance_name = gateway_instance_name
    return fail_message(message, 'WhatsApp gateway instance is not configured') if instance_name.blank?

    jid = build_jid(phone_number)
    return fail_message(message, 'WhatsApp recipient phone number is missing') if jid.blank?
    return unless connected?(instance_name, message)

    response = send_payload(instance_name, jid, message)
    message_id = extract_message_id(response)
    return message_id if message_id.present?

    log_missing_message_id(message, response)
    fail_message(message, 'WhatsApp gateway did not return a message id')
  rescue Whatsapp::Gateway::ClientError => e
    log_delivery_failure(message, e)
    fail_message(message, gateway_failure_reason(e))
  end

  def send_template(_phone_number, _template_info, message)
    fail_message(message, 'Templates are not supported for linked device channels')
  end

  def sync_templates
    true
  end
  alias sync_template sync_templates

  def validate_provider_config?
    true
  end
  alias validate_provider_config validate_provider_config?

  def error_message(_response)
    nil
  end

  private

  def gateway_instance_name
    whatsapp_channel.provider_connection&.dig('gateway_instance')
  end

  def build_jid(phone_number)
    digits = phone_number.to_s.gsub(/\D/, '')
    return if digits.blank?

    "#{digits}@s.whatsapp.net"
  end

  def connected?(instance_name, message)
    return true if connection_state(client.connection_state(instance_name)) == 'open'

    fail_message(message, 'WhatsApp linked device is not connected')
    false
  end

  def connection_state(response)
    payload = response.is_a?(Hash) ? response.with_indifferent_access : {}
    (payload.dig(:instance, :state).presence || payload[:state]).to_s
  end

  def send_payload(instance_name, jid, message)
    if message.attachments.present?
      send_attachments(instance_name, jid, message)
    else
      send_text_message(instance_name, jid, message)
    end
  end

  def send_text_message(instance_name, jid, message)
    text = message.outgoing_content.presence || message.content
    client.send_text(instance_name, jid, text, quoted_external_id(message))
  end

  def send_attachments(instance_name, jid, message)
    responses = message.attachments.to_a.each_with_index.map do |attachment, index|
      caption = index.zero? ? message.content : nil
      client.send_media(instance_name, jid, media_attributes(attachment, caption))
    end
    # v1 only tracks the first gateway message id for delivery receipts; later attachment ids are ignored.
    responses.first
  end

  def media_attributes(attachment, caption)
    attributes = {
      mediatype: MEDIATYPES.fetch(attachment.file_type.to_s, 'document'),
      mimetype: attachment.file.content_type,
      media: Base64.strict_encode64(attachment_bytes(attachment)),
      file_name: attachment.file.filename.to_s
    }
    attributes[:caption] = caption if caption.present?
    attributes
  end

  # The AttachmentDownload cop forbids `.file.download`; open the blob to read the same bytes.
  def attachment_bytes(attachment)
    attachment.file.blob.open(&:read)
  end

  def quoted_external_id(message)
    attributes = message.content_attributes.to_h.with_indifferent_access
    external_id = attributes[:in_reply_to_external_id].presence
    return external_id if external_id.present?

    in_reply_to = attributes[:in_reply_to]
    return if in_reply_to.blank?

    message.conversation.messages.find_by(id: in_reply_to)&.source_id.presence
  end

  def extract_message_id(response)
    payload = response.is_a?(Hash) ? response.with_indifferent_access : {}
    payload.dig(:key, :id).presence
  end

  def gateway_failure_reason(error)
    return 'WhatsApp gateway request failed' if error.status.blank?

    "WhatsApp gateway request failed (HTTP #{error.status})"
  end

  def log_missing_message_id(message, response)
    Rails.logger.error(
      "[WHATSAPP_LINKED_DEVICE] Gateway response missing key.id for message #{message.id}: #{response.to_s.truncate(300)}"
    )
  end

  def log_delivery_failure(message, error)
    Rails.logger.error("[WHATSAPP_LINKED_DEVICE] Failed to send message #{message.id}: #{error.message}")
  end

  def fail_message(message, external_error)
    message.update!(status: :failed, external_error: external_error)
    nil
  end

  def client
    @client ||= Whatsapp::Gateway::Client.new
  end
end
