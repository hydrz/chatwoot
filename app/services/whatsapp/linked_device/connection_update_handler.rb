class Whatsapp::LinkedDevice::ConnectionUpdateHandler
  CONNECTION_STATES = %w[open connecting close].freeze

  def initialize(inbox:, data:)
    @inbox = inbox
    @data = data.is_a?(Hash) ? data.with_indifferent_access : ActiveSupport::HashWithIndifferentAccess.new
  end

  def perform
    channel = @inbox.channel
    state = @data[:state].presence || @data.dig(:connection, :state).presence
    connection = channel.provider_connection.to_h.deep_dup
    apply_state(connection, state)
    connection['last_seen_at'] = Time.current.iso8601
    channel.update!(provider_connection: connection)
    backfill_details(channel) if state.to_s == 'open'
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[WHATSAPP_LINKED_DEVICE] Failed to update connection for channel #{@inbox.channel_id}: #{e.message}")
  end

  private

  def apply_state(connection, state)
    if CONNECTION_STATES.include?(state.to_s)
      connection['state'] = state.to_s
    else
      log_ignored("connection.update state=#{state} statusReason=#{@data[:statusReason]}")
    end
  end

  def backfill_details(channel)
    instance_name = channel.provider_connection.to_h['gateway_instance']
    return if instance_name.blank?

    instance = find_gateway_instance(instance_name)
    return if instance.blank?

    phone_number = phone_number_from_owner_jid(instance['ownerJid'])
    profile_name = instance['profileName'].presence
    update_channel_phone_number(channel, phone_number)
    persist_connection_details(channel, phone_number, profile_name)
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP_LINKED_DEVICE] Connection details backfill failed for channel #{channel.id}: #{e.message}")
  end

  def persist_connection_details(channel, phone_number, profile_name)
    connection = channel.provider_connection.to_h.deep_dup
    connection['phone_number'] = phone_number if phone_number.present?
    connection['profile_name'] = profile_name if profile_name.present?
    channel.update!(provider_connection: connection)
  end

  def find_gateway_instance(instance_name)
    payload = Whatsapp::Gateway::Client.new.fetch_instances
    gateway_items(payload).filter_map { |item| item.to_h.with_indifferent_access if item.is_a?(Hash) }.find do |item|
      [item[:name], item[:instanceName]].compact.map(&:to_s).include?(instance_name.to_s)
    end
  end

  def gateway_items(payload)
    return payload if payload.is_a?(Array)
    return [] unless payload.is_a?(Hash)

    normalized_payload = payload.with_indifferent_access
    Array(normalized_payload[:instances] || normalized_payload[:data])
  end

  def phone_number_from_owner_jid(owner_jid)
    return if owner_jid.blank?

    digits = owner_jid.to_s.split('@').first.to_s.split(':').first.to_s.gsub(/\D/, '')
    digits.present? ? "+#{digits}" : nil
  end

  def update_channel_phone_number(channel, phone_number)
    return if phone_number.blank? || channel.phone_number.present?

    channel.update!(phone_number: phone_number)
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn("[WHATSAPP_LINKED_DEVICE] Could not set phone number for channel #{channel.id}: #{e.message}")
  end

  def log_ignored(reason)
    Rails.logger.info("[WHATSAPP_LINKED_DEVICE] Ignored #{reason}")
  end
end
