class Whatsapp::LinkedDevice::MessageNormalizer
  GROUP_JID_SUFFIX = '@g.us'.freeze
  LID_SUFFIX = '@lid'.freeze

  MEDIA_MESSAGE_TYPES = {
    'imageMessage' => 'image',
    'videoMessage' => 'video',
    'ptvMessage' => 'video',
    'documentMessage' => 'document',
    'audioMessage' => 'audio',
    'stickerMessage' => 'sticker'
  }.freeze

  DEFAULT_MEDIA_EXTENSIONS = {
    'image' => 'jpg',
    'video' => 'mp4',
    'document' => 'bin',
    'audio' => 'ogg',
    'sticker' => 'webp'
  }.freeze

  DEFAULT_MEDIA_MIME_TYPES = {
    'image' => 'image/jpeg',
    'video' => 'video/mp4',
    'document' => 'application/octet-stream',
    'audio' => 'audio/ogg',
    'sticker' => 'image/webp'
  }.freeze

  def initialize(data:)
    data = data.first if data.is_a?(Array)
    @data = data.is_a?(Hash) ? data.with_indifferent_access : ActiveSupport::HashWithIndifferentAccess.new
    @key = @data[:key].is_a?(Hash) ? @data[:key].with_indifferent_access : ActiveSupport::HashWithIndifferentAccess.new
  end

  def normalize
    return if @key.blank? || @key[:id].blank?
    return if ignore_message?

    raw_message = @data[:message]
    unless raw_message.is_a?(Hash)
      log_ignored("message without body key=#{@key[:id]}")
      return
    end

    content = normalize_content(raw_message.with_indifferent_access)
    return if content.blank?

    source_id = resolve_source_id
    message = { 'id' => @key[:id].to_s, 'from' => source_id, 'type' => content['type'] }.merge(content)
    contact = { 'wa_id' => source_id, 'profile' => { 'name' => @data[:pushName].presence } }
    {
      params: { 'messages' => [message], 'contacts' => [contact] }.with_indifferent_access,
      whatsapp_lid: resolved_lid
    }
  end

  private

  def ignore_message?
    remote_jid = @key[:remoteJid].to_s
    if remote_jid.end_with?(GROUP_JID_SUFFIX)
      log_ignored("group message key=#{@key[:id]}")
      return true
    end

    return false unless ActiveModel::Type::Boolean.new.cast(@key[:fromMe])

    log_ignored("fromMe message key=#{@key[:id]}")
    true
  end

  def resolve_source_id
    remote_jid = @key[:remoteJid].to_s
    candidate = resolve_phone_candidate(remote_jid)
    digits = jid_to_digits(candidate)
    digits.presence || candidate.to_s.split('@').first
  end

  def resolve_phone_candidate(remote_jid)
    return remote_jid unless remote_jid.end_with?(LID_SUFFIX)

    @key[:remoteJidAlt].presence || @key[:participantPn].presence || remote_jid
  end

  def jid_to_digits(jid)
    jid.to_s.split('@').first.to_s.split(':').first.to_s.gsub(/\D/, '')
  end

  def resolved_lid
    [@key[:remoteJid], @key[:remoteJidAlt], @key[:participantLid]].map(&:to_s).find { |value| value.end_with?(LID_SUFFIX) }.presence
  end

  def normalize_content(raw_message)
    return text_content(raw_message[:conversation].to_s) if raw_message.key?('conversation')
    return extended_text_content(raw_message) if raw_message[:extendedTextMessage].is_a?(Hash)
    return media_content_for(raw_message) if media_present?(raw_message)
    return location_content(raw_message[:locationMessage]) if raw_message[:locationMessage].is_a?(Hash)
    return contact_content(raw_message[:contactMessage]) if raw_message[:contactMessage].is_a?(Hash)

    log_ignored("unsupported message keys=#{raw_message.keys.join(',')}")
    nil
  end

  def extended_text_content(raw_message)
    payload = raw_message[:extendedTextMessage].with_indifferent_access
    text_content(payload[:text].to_s).merge(context_attributes(payload))
  end

  def text_content(body)
    { 'type' => 'text', 'text' => { 'body' => body } }
  end

  def media_present?(raw_message)
    MEDIA_MESSAGE_TYPES.keys.any? { |message_name| raw_message[message_name].is_a?(Hash) }
  end

  def media_content_for(raw_message)
    message_name, type = MEDIA_MESSAGE_TYPES.find { |name, _| raw_message[name].is_a?(Hash) }
    payload = raw_message[message_name].with_indifferent_access
    media_content(type, payload, raw_message[:base64]).merge(context_attributes(payload))
  end

  def media_content(type, media_payload, base64)
    caption = media_payload[:caption].to_s
    {
      'type' => type,
      type => {
        'caption' => caption,
        'filename' => media_filename(type, media_payload),
        'mime_type' => media_payload[:mimetype].presence || DEFAULT_MEDIA_MIME_TYPES[type],
        'base64' => base64
      },
      'text' => { 'body' => caption }
    }
  end

  def media_filename(type, media_payload)
    return media_payload[:fileName].to_s if media_payload[:fileName].present?

    extension = media_payload[:mimetype].to_s.split('/').last.to_s.split('+').first.presence || DEFAULT_MEDIA_EXTENSIONS[type]
    "#{type}.#{extension}"
  end

  def location_content(raw_payload)
    payload = raw_payload.with_indifferent_access
    location = build_location(payload)
    {
      'type' => 'location',
      'location' => location,
      'text' => { 'body' => location_text(location) }
    }.merge(context_attributes(payload))
  end

  def build_location(payload)
    {
      'latitude' => payload[:degreesLatitude] || payload[:latitude],
      'longitude' => payload[:degreesLongitude] || payload[:longitude],
      'name' => payload[:name],
      'address' => payload[:address],
      'url' => payload[:url]
    }.compact
  end

  def location_text(location)
    label = [location['name'], location['address']].compact_blank.join(', ')
    coordinates = [location['latitude'], location['longitude']].compact.join(', ')
    return coordinates if label.blank?
    return label if coordinates.blank?

    "#{label} (#{coordinates})"
  end

  def contact_content(raw_payload)
    payload = raw_payload.with_indifferent_access
    display_name = payload[:displayName].to_s
    phone = vcard_phone(payload[:vcard])
    body = phone.present? ? "#{display_name} (#{phone})" : display_name
    text_content(body).merge(context_attributes(payload))
  end

  def vcard_phone(vcard)
    return if vcard.blank?

    tel = vcard.to_s[/^TEL[^\r\n]*:\s*([+\d][\d\s().-]{2,})/i, 1]
    return tel.strip if tel.present?

    waid = vcard.to_s[/waid=(\d+)/i, 1]
    waid.present? ? "+#{waid}" : nil
  end

  def context_attributes(payload)
    stanza_id = payload.dig(:contextInfo, :stanzaId)
    stanza_id.present? ? { 'context' => { 'id' => stanza_id.to_s } } : {}
  end

  def log_ignored(reason)
    Rails.logger.info("[WHATSAPP_LINKED_DEVICE] Ignored #{reason}")
  end
end
