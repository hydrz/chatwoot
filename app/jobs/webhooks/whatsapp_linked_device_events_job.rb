class Webhooks::WhatsappLinkedDeviceEventsJob < ApplicationJob
  SUPPORTED_EVENTS = %w[messages.upsert messages.update connection.update].freeze

  queue_as :low

  def perform(channel_id:, event:, payload:)
    channel = Channel::Whatsapp.find_by(id: channel_id)
    return if channel.blank? || channel.inbox.blank?

    payload = payload.to_h.with_indifferent_access
    unless instance_matches?(channel, payload['instance'])
      log_dropped(channel, event, "instance mismatch: #{payload['instance']}")
      return
    end

    unless SUPPORTED_EVENTS.include?(event.to_s)
      log_dropped(channel, event, 'unsupported event')
      return
    end

    Whatsapp::LinkedDevice::IncomingMessageService.new(inbox: channel.inbox, params: payload).perform
  end

  private

  def instance_matches?(channel, instance)
    expected = channel.provider_connection.to_h['gateway_instance']
    instance.present? && expected.present? && instance.to_s == expected.to_s
  end

  def log_dropped(channel, event, reason)
    Rails.logger.warn("[WHATSAPP_LINKED_DEVICE] Dropped #{event} for channel #{channel.id}: #{reason}")
  end
end
