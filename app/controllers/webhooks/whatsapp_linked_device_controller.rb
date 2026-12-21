class Webhooks::WhatsappLinkedDeviceController < ActionController::API
  def process_payload
    channel = Channel::Whatsapp.find_by_linked_device_webhook_secret(params[:webhook_secret])
    return head :not_found if channel.blank?

    payload = params.to_unsafe_h.except('controller', 'action', 'webhook_secret')
    Webhooks::WhatsappLinkedDeviceEventsJob.perform_later(
      channel_id: channel.id,
      event: payload['event'],
      payload: payload
    )
    head :ok
  end
end
