require 'rails_helper'
require 'base64'

RSpec.describe Whatsapp::Providers::WhatsappLinkedDeviceService do
  subject(:service) { described_class.new(whatsapp_channel: whatsapp_channel) }

  let(:instance_name) { 'acct1-inbox1-abc123' }
  let(:whatsapp_channel) do
    create(
      :channel_whatsapp,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => 'linked-device-secret' },
      provider_connection: { 'gateway_instance' => instance_name, 'state' => 'open' },
      sync_templates: false,
      validate_provider_config: false
    )
  end
  let(:conversation) { create(:conversation, inbox: whatsapp_channel.inbox) }
  let(:message) do
    create(:message, conversation: conversation, message_type: :outgoing, content: 'Hello there',
                     inbox: whatsapp_channel.inbox, source_id: 'external_id')
  end
  let(:client) { instance_double(Whatsapp::Gateway::Client) }
  let(:jid) { '8615059155869@s.whatsapp.net' }
  let(:gateway_message_id) { 'BAE5-outbound-1' }
  let(:gateway_response) { { 'key' => { 'id' => gateway_message_id } } }

  before do
    allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
    allow(client).to receive(:connection_state)
      .with(instance_name)
      .and_return({ 'instance' => { 'state' => 'open' } })
  end

  describe '#send_message' do
    it 'sends normalized text to the gateway and returns the gateway message id' do
      expect(client).to receive(:send_text)
        .with(instance_name, jid, 'Hello there', nil)
        .and_return(gateway_response)

      expect(service.send_message('+8615059155869', message)).to eq(gateway_message_id)
    end

    it 'uses in_reply_to_external_id as the quoted message id' do
      allow(message).to receive(:content_attributes)
        .and_return({ 'in_reply_to_external_id' => 'quoted-gateway-id' })
      expect(client).to receive(:send_text)
        .with(instance_name, jid, 'Hello there', 'quoted-gateway-id')
        .and_return(gateway_response)

      expect(service.send_message('+8615059155869', message)).to eq(gateway_message_id)
    end

    it 'resolves in_reply_to to the original message source_id in the conversation' do
      original = create(:message, conversation: conversation, message_type: :incoming, content: 'Original',
                                  inbox: whatsapp_channel.inbox, source_id: 'original-gateway-id')
      allow(message).to receive(:content_attributes).and_return({ 'in_reply_to' => original.id })
      expect(client).to receive(:send_text)
        .with(instance_name, jid, 'Hello there', 'original-gateway-id')
        .and_return(gateway_response)

      expect(service.send_message('+8615059155869', message)).to eq(gateway_message_id)
    end

    it 'sends each attachment as a gateway media message and returns the first message id' do
      attach_file(message, :image, 'spec/assets/avatar.png', 'avatar.png', 'image/png')
      attach_file(message, :file, 'spec/assets/sample.pdf', 'sample.pdf', 'application/pdf')

      expect(client).to receive(:send_media)
        .with(instance_name, jid, { mediatype: 'image', mimetype: 'image/png',
                                    media: Base64.strict_encode64(File.binread('spec/assets/avatar.png')),
                                    file_name: 'avatar.png', caption: 'Hello there' })
        .ordered.and_return(gateway_response)
      expect(client).to receive(:send_media)
        .with(instance_name, jid, { mediatype: 'document', mimetype: 'application/pdf',
                                    media: Base64.strict_encode64(File.binread('spec/assets/sample.pdf')),
                                    file_name: 'sample.pdf' })
        .ordered.and_return({ 'key' => { 'id' => 'second-gateway-id' } })

      expect(service.send_message('+8615059155869', message)).to eq(gateway_message_id)
    end

    it 'marks the message failed when the linked device is not connected' do
      allow(client).to receive(:connection_state)
        .with(instance_name)
        .and_return({ 'instance' => { 'state' => 'close' } })
      expect(client).not_to receive(:send_text)

      expect(service.send_message('+8615059155869', message)).to be_nil
      expect(message.reload).to have_attributes(status: 'failed',
                                                external_error: 'WhatsApp linked device is not connected')
    end

    it 'marks the message failed when the gateway instance is not configured' do
      whatsapp_channel.update!(provider_connection: {})

      expect(service.send_message('+8615059155869', message)).to be_nil
      expect(message.reload).to have_attributes(status: 'failed',
                                                external_error: 'WhatsApp gateway instance is not configured')
    end

    it 'marks the message failed and returns nil when the gateway request fails' do
      allow(client).to receive(:send_text)
        .and_raise(Whatsapp::Gateway::ClientError.new('gateway error body detail', status: 503, body: 'raw body'))
      allow(Rails.logger).to receive(:error)

      expect(service.send_message('+8615059155869', message)).to be_nil
      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq('WhatsApp gateway request failed (HTTP 503)')
      expect(message.external_error).not_to include('raw body')
      expect(Rails.logger).to have_received(:error).with(/gateway error body detail/)
    end

    it 'marks the message failed when the connection state check raises a client error' do
      allow(client).to receive(:connection_state).and_raise(Whatsapp::Gateway::ClientError, 'unreachable')
      expect(client).not_to receive(:send_text)

      expect(service.send_message('+8615059155869', message)).to be_nil
      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq('WhatsApp gateway request failed')
    end
  end

  describe '#send_template' do
    it 'marks the message failed because templates are not supported' do
      expect(service.send_template('+8615059155869', { name: 'template' }, message)).to be_nil
      expect(message.reload.status).to eq('failed')
      expect(message.external_error).to eq('Templates are not supported for linked device channels')
    end
  end

  describe '#sync_templates' do
    it 'is a no-op that succeeds' do
      expect(service.sync_templates).to be(true)
    end
  end

  def attach_file(message, file_type, path, filename, content_type)
    attachment = message.attachments.new(account_id: message.account_id, file_type: file_type)
    attachment.file.attach(io: Rails.root.join(path).open, filename: filename, content_type: content_type)
    attachment.save!
  end
end
