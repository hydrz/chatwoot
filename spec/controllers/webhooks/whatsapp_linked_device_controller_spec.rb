require 'rails_helper'

RSpec.describe 'Webhooks::WhatsappLinkedDeviceController', type: :request do
  let(:webhook_secret) { 'linked-device-secret' }
  let!(:channel) do
    create(
      :channel_whatsapp,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => webhook_secret },
      provider_connection: { 'gateway_instance' => 'acct1-inbox1-abc123', 'state' => 'connecting' },
      sync_templates: false,
      validate_provider_config: false
    )
  end
  let(:payload) do
    {
      event: 'messages.upsert',
      instance: 'acct1-inbox1-abc123',
      data: {
        key: { remoteJid: '447546309637@s.whatsapp.net', fromMe: false, id: 'msg-1' },
        message: { conversation: 'Hello' },
        pushName: 'Alice'
      }
    }
  end

  def post_webhook(body = payload, secret: webhook_secret)
    post "/webhooks/whatsapp_linked_device/#{secret}",
         params: body.to_json,
         headers: { 'CONTENT_TYPE' => 'application/json' }
  end

  describe 'POST /webhooks/whatsapp_linked_device/:webhook_secret' do
    before do
      allow(Webhooks::WhatsappLinkedDeviceEventsJob).to receive(:perform_later)
    end

    it 'returns not found for an unknown webhook secret' do
      post_webhook(secret: 'unknown-secret')

      expect(response).to have_http_status(:not_found)
      expect(Webhooks::WhatsappLinkedDeviceEventsJob).not_to have_received(:perform_later)
    end

    it 'enqueues the event job with the channel, event and payload' do
      post_webhook

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappLinkedDeviceEventsJob).to have_received(:perform_later).with(
        channel_id: channel.id,
        event: 'messages.upsert',
        payload: hash_including(
          'event' => 'messages.upsert',
          'instance' => 'acct1-inbox1-abc123',
          'data' => hash_including('pushName' => 'Alice')
        )
      )
    end
  end
end
