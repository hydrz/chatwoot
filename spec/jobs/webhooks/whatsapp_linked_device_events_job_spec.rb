require 'rails_helper'

RSpec.describe Webhooks::WhatsappLinkedDeviceEventsJob do
  let(:channel) do
    create(
      :channel_whatsapp,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => 'linked-device-secret' },
      provider_connection: { 'gateway_instance' => 'acct1-inbox1-abc123', 'state' => 'connecting' },
      sync_templates: false,
      validate_provider_config: false
    )
  end
  let(:payload) do
    {
      'event' => 'messages.upsert',
      'instance' => 'acct1-inbox1-abc123',
      'data' => {
        'key' => { 'remoteJid' => '447546309637@s.whatsapp.net', 'fromMe' => false, 'id' => 'msg-1' },
        'message' => { 'conversation' => 'Hello' },
        'pushName' => 'Alice'
      }
    }
  end
  let(:incoming_service) { instance_double(Whatsapp::LinkedDevice::IncomingMessageService, perform: nil) }

  before do
    allow(Whatsapp::LinkedDevice::IncomingMessageService).to receive(:new).and_return(incoming_service)
  end

  it 'enqueues on the low queue' do
    expect { described_class.perform_later(channel_id: channel.id, event: 'messages.upsert', payload: payload) }
      .to have_enqueued_job(described_class).on_queue('low')
  end

  it 'dispatches a supported event whose instance matches the channel' do
    described_class.perform_now(channel_id: channel.id, event: 'messages.upsert', payload: payload)

    expect(Whatsapp::LinkedDevice::IncomingMessageService).to have_received(:new)
      .with(inbox: channel.inbox, params: hash_including('instance' => 'acct1-inbox1-abc123'))
    expect(incoming_service).to have_received(:perform)
  end

  it 'drops events from a different instance' do
    described_class.perform_now(channel_id: channel.id, event: 'messages.upsert', payload: payload.merge('instance' => 'other-instance'))

    expect(Whatsapp::LinkedDevice::IncomingMessageService).not_to have_received(:new)
  end

  it 'drops unsupported events' do
    described_class.perform_now(channel_id: channel.id, event: 'group.update', payload: payload)

    expect(Whatsapp::LinkedDevice::IncomingMessageService).not_to have_received(:new)
  end
end
