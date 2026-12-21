require 'rails_helper'

RSpec.describe Whatsapp::LinkedDevice::MessagesUpdateHandler do
  let(:channel) do
    create(
      :channel_whatsapp,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => 'linked-device-secret' },
      provider_connection: { 'gateway_instance' => 'acct1-inbox1-abc123', 'state' => 'open' },
      sync_templates: false,
      validate_provider_config: false
    )
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, inbox: inbox) }
  let!(:message) do
    create(:message, conversation: conversation, inbox: inbox, message_type: :outgoing,
                     content: 'Waiting for status', source_id: 'BAE5-status-1', status: :sent)
  end

  def perform(data)
    described_class.new(inbox: inbox, payload: { event: 'messages.update', data: data }.with_indifferent_access).perform
  end

  describe '#perform' do
    it 'maps the flat SERVER_ACK status to sent' do
      expect(Messages::StatusUpdateService).to receive(:new)
        .with(message, 'sent')
        .and_return(instance_double(Messages::StatusUpdateService, perform: nil))

      perform({ keyId: 'BAE5-status-1', remoteJid: '447546309637@s.whatsapp.net', fromMe: true,
                status: 'SERVER_ACK', instanceId: 'inst-1', messageId: 'msg-1' })
    end

    it 'maps the flat DELIVERY_ACK status to delivered' do
      perform({ keyId: 'BAE5-status-1', remoteJid: '447546309637@s.whatsapp.net', fromMe: true,
                status: 'DELIVERY_ACK', instanceId: 'inst-1', messageId: 'msg-1' })

      expect(message.reload.status).to eq('delivered')
    end

    it 'maps the flat READ status to read' do
      perform({ keyId: 'BAE5-status-1', remoteJid: '447546309637@s.whatsapp.net', fromMe: true,
                status: 'READ', instanceId: 'inst-1', messageId: 'msg-1' })

      expect(message.reload.status).to eq('read')
    end

    it 'maps the flat PLAYED status to read' do
      perform({ key_id: 'BAE5-status-1', remoteJid: '447546309637@s.whatsapp.net', fromMe: true,
                status: 'PLAYED', instanceId: 'inst-1', messageId: 'msg-1' })

      expect(message.reload.status).to eq('read')
    end

    it 'ignores unknown flat status strings' do
      expect(Messages::StatusUpdateService).not_to receive(:new)

      perform({ keyId: 'BAE5-status-1', status: 'SOMETHING_NEW' })

      expect(message.reload.status).to eq('sent')
    end

    it 'safely skips flat updates whose keyId does not match a message' do
      expect(Messages::StatusUpdateService).not_to receive(:new)

      expect { perform({ keyId: 'UNKNOWN-MSG', status: 'READ' }) }.not_to raise_error
    end

    it 'processes flat updates inside a batch array' do
      perform([
                { keyId: 'BAE5-status-1', status: 'DELIVERY_ACK' },
                { keyId: 'UNKNOWN-MSG', status: 'READ' }
              ])

      expect(message.reload.status).to eq('delivered')
    end

    it 'still processes the nested numeric status shape' do
      perform([{ key: { id: 'BAE5-status-1' }, update: { status: 4 } }])

      expect(message.reload.status).to eq('read')
    end
  end
end
