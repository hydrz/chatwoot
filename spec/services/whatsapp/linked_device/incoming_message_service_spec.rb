require 'rails_helper'
require 'base64'

# Fixtures follow the general webhook shape of the gateway (v2.3):
#   { "event": "...", "instance": "...", "data": { ... } }
# messages.upsert data carries Baileys WAMessage fields (key, pushName, message, messageTimestamp);
# with webhookBase64 enabled, media data is attached at data.message.base64.
# messages.update data is an array of { key, update: { status } } entries (2 sent, 3 delivered, 4/5 read).
# connection.update data carries state (open/connecting/close) and statusReason.
RSpec.describe Whatsapp::LinkedDevice::IncomingMessageService do
  let(:channel) do
    create(
      :channel_whatsapp,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => 'linked-device-secret' },
      provider_connection: { 'gateway_instance' => instance_name, 'state' => 'connecting' },
      sync_templates: false,
      validate_provider_config: false
    )
  end
  let(:instance_name) { 'acct1-inbox1-abc123' }
  let(:sample_png_base64) { Base64.strict_encode64(File.binread('spec/assets/sample.png')) }
  let(:sender_remote_jid) { '447546309637@s.whatsapp.net' }

  after do
    Redis::Alfred.scan_each(match: 'MESSAGE_SOURCE_KEY::*') { |key| Redis::Alfred.delete(key) }
  end

  def upsert_payload(key:, message:, push_name: 'Alice')
    {
      event: 'messages.upsert',
      instance: instance_name,
      data: {
        key: key,
        pushName: push_name,
        message: message,
        messageTimestamp: 1_700_000_000
      }
    }.with_indifferent_access
  end

  def perform_event(payload)
    described_class.new(inbox: channel.inbox, params: payload).perform
  end

  describe 'messages.upsert' do
    it 'creates the contact, conversation and text message' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-text-1' },
        message: { conversation: 'Hello there' },
        push_name: 'Alice'
      )

      expect { perform_event(payload) }
        .to change(Message, :count).by(1)
        .and change(Conversation, :count).by(1)
        .and change(ContactInbox, :count).by(1)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-text-1')
      contact_inbox = channel.inbox.contact_inboxes.find_by!(source_id: '447546309637')
      contact = contact_inbox.contact

      expect(contact.name).to eq('Alice')
      expect(contact.phone_number).to eq('+447546309637')
      expect(message.content).to eq('Hello there')
      expect(message.message_type).to eq('incoming')
      expect(message.sender).to eq(contact)
      expect(message.conversation.contact_inbox).to eq(contact_inbox)
    end

    it 'resolves the real phone number for @lid messages from remoteJidAlt' do
      payload = upsert_payload(
        key: { remoteJid: '123456789012345@lid', remoteJidAlt: sender_remote_jid, fromMe: false, id: 'BAE5-lid-1' },
        message: { conversation: 'From a LID chat' },
        push_name: 'Bob'
      )

      perform_event(payload)

      contact_inbox = channel.inbox.contact_inboxes.find_by!(source_id: '447546309637')
      contact = contact_inbox.contact
      expect(contact.phone_number).to eq('+447546309637')
      expect(contact.name).to eq('Bob')
      expect(contact.additional_attributes['whatsapp_lid']).to eq('123456789012345@lid')
      expect(channel.inbox.messages.find_by!(source_id: 'BAE5-lid-1').content).to eq('From a LID chat')
    end

    it 'stores an image with decoded base64 data as a readable attachment' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-image-1' },
        message: {
          imageMessage: { caption: 'Look at this', mimetype: 'image/png', fileName: 'photo.png' },
          base64: sample_png_base64
        }
      )

      perform_event(payload)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-image-1')
      attachment = message.attachments.first
      expect(message.content).to eq('Look at this')
      expect(message.attachments.count).to eq(1)
      expect(attachment.file_type).to eq('image')
      expect(attachment.file.filename.to_s).to eq('photo.png')
      expect(attachment.file.content_type).to eq('image/png')
      expect(attachment.file.download).to eq(File.binread('spec/assets/sample.png'))
    end

    it 'stores a ptvMessage as a video attachment' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-ptv-1' },
        message: {
          messageContextInfo: { deviceListMetadata: {} },
          ptvMessage: { caption: 'Round video', mimetype: 'video/mp4', fileName: 'note.mp4' },
          base64: Base64.strict_encode64(File.binread('spec/assets/sample.mp4'))
        }
      )

      perform_event(payload)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-ptv-1')
      attachment = message.attachments.first
      expect(message.content).to eq('Round video')
      expect(message.attachments.count).to eq(1)
      expect(attachment.file_type).to eq('video')
      expect(attachment.file.filename.to_s).to eq('note.mp4')
      expect(attachment.file.content_type).to eq('video/mp4')
      expect(attachment.file.download).to eq(File.binread('spec/assets/sample.mp4'))
    end

    it 'downloads ptvMessage media from the gateway when the payload has no base64' do
      sample_mp4_base64 = Base64.strict_encode64(File.binread('spec/assets/sample.mp4'))
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-ptv-gateway-1' },
        message: { ptvMessage: { caption: 'Fetched round video', mimetype: 'video/mp4', fileName: 'note.mp4' } }
      )
      client = instance_double(Whatsapp::Gateway::Client)
      allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
      expect(client).to receive(:get_media_base64)
        .with(instance_name, hash_including(key: hash_including(id: 'BAE5-ptv-gateway-1')))
        .and_return('base64' => sample_mp4_base64, 'mimetype' => 'video/mp4')

      perform_event(payload)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-ptv-gateway-1')
      attachment = message.attachments.first
      expect(message.content).to eq('Fetched round video')
      expect(attachment.file_type).to eq('video')
      expect(attachment.file.content_type).to eq('video/mp4')
      expect(attachment.file.download).to eq(File.binread('spec/assets/sample.mp4'))
    end

    it 'still creates the message when media base64 is missing' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-image-no-data' },
        message: { imageMessage: { caption: 'No bytes', mimetype: 'image/jpeg' } }
      )
      client = instance_double(Whatsapp::Gateway::Client)
      allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
      allow(client).to receive(:get_media_base64).and_return({})

      expect { perform_event(payload) }.to change(Message, :count).by(1)
      message = channel.inbox.messages.find_by!(source_id: 'BAE5-image-no-data')
      expect(message.content).to eq('No bytes')
      expect(message.attachments).to be_empty
    end

    it 'downloads media from the gateway when the payload has no base64' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-image-gateway-1' },
        message: { imageMessage: { caption: 'Fetched from gateway', mimetype: 'image/png', fileName: 'photo.png' } }
      )
      client = instance_double(Whatsapp::Gateway::Client)
      allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
      expect(client).to receive(:get_media_base64)
        .with(instance_name, hash_including(key: hash_including(id: 'BAE5-image-gateway-1')))
        .and_return('base64' => sample_png_base64, 'mimetype' => 'image/png')

      perform_event(payload)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-image-gateway-1')
      attachment = message.attachments.first
      expect(message.content).to eq('Fetched from gateway')
      expect(message.attachments.count).to eq(1)
      expect(attachment.file_type).to eq('image')
      expect(attachment.file.filename.to_s).to eq('photo.png')
      expect(attachment.file.content_type).to eq('image/png')
      expect(attachment.file.download).to eq(File.binread('spec/assets/sample.png'))
    end

    it 'still creates the message without attachments when the gateway media download fails' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-image-gateway-error' },
        message: { imageMessage: { caption: 'Gateway down', mimetype: 'image/jpeg' } }
      )
      client = instance_double(Whatsapp::Gateway::Client)
      allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
      allow(client).to receive(:get_media_base64).and_raise(Whatsapp::Gateway::ClientError, 'gateway down')

      expect { perform_event(payload) }.to change(Message, :count).by(1)
      message = channel.inbox.messages.find_by!(source_id: 'BAE5-image-gateway-error')
      expect(message.content).to eq('Gateway down')
      expect(message.attachments).to be_empty
    end

    it 'links quoted replies to the original message' do
      original_payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-original-1' },
        message: { conversation: 'Original' }
      )
      perform_event(original_payload)

      reply_payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-reply-1' },
        message: { extendedTextMessage: { text: 'Reply text', contextInfo: { stanzaId: 'BAE5-original-1' } } }
      )
      perform_event(reply_payload)

      original = channel.inbox.messages.find_by!(source_id: 'BAE5-original-1')
      reply = channel.inbox.messages.find_by!(source_id: 'BAE5-reply-1')
      expect(reply.content).to eq('Reply text')
      expect(reply.content_attributes['in_reply_to']).to eq(original.id)
      expect(reply.content_attributes['in_reply_to_external_id']).to eq('BAE5-original-1')
    end

    it 'ignores group messages' do
      payload = upsert_payload(
        key: { remoteJid: '120363000000000@g.us', participant: sender_remote_jid, fromMe: false, id: 'BAE5-group-1' },
        message: { conversation: 'Group message' }
      )

      expect { perform_event(payload) }.not_to(change { [Message.count, Conversation.count, ContactInbox.count] })
    end

    it 'ignores messages sent by the linked device itself' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: true, id: 'BAE5-from-me-1' },
        message: { conversation: 'Sent from phone' }
      )

      expect { perform_event(payload) }.not_to(change { [Message.count, Conversation.count, ContactInbox.count] })
    end

    it 'skips duplicate deliveries with the same key.id' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-dup-1' },
        message: { conversation: 'Only once' }
      )
      perform_event(payload)

      expect { perform_event(payload) }.not_to(change { [Message.count, Conversation.count] })
      expect(channel.inbox.messages.where(source_id: 'BAE5-dup-1').count).to eq(1)
    end

    it 'creates a text summary and location attachment for location messages' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-location-1' },
        message: {
          locationMessage: {
            degreesLatitude: 37.7893768,
            degreesLongitude: -122.3895553,
            name: 'Bay Bridge',
            address: 'San Francisco, CA, USA',
            url: 'http://location_url.test'
          }
        }
      )

      perform_event(payload)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-location-1')
      expect(message.content).to include('Bay Bridge', 'San Francisco, CA, USA', '37.7893768', '-122.3895553')
      attachment = message.attachments.first
      expect(attachment.file_type).to eq('location')
      expect(attachment.fallback_title).to eq('Bay Bridge, San Francisco, CA, USA')
      expect(attachment.coordinates_lat).to eq(37.7893768)
      expect(attachment.coordinates_long).to eq(-122.3895553)
      expect(attachment.external_url).to eq('http://location_url.test')
    end

    it 'creates a text message from a contact card including the parsed number' do
      payload = upsert_payload(
        key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-contact-1' },
        message: {
          contactMessage: {
            displayName: 'Jane Doe',
            vcard: "BEGIN:VCARD\nVERSION:3.0\nFN:Jane Doe\nTEL;type=CELL;waid=447546309637:+44 7546 309637\nEND:VCARD"
          }
        }
      )

      perform_event(payload)

      message = channel.inbox.messages.find_by!(source_id: 'BAE5-contact-1')
      expect(message.content).to include('Jane Doe', '+44 7546 309637')
    end
  end

  describe 'messages.update' do
    it 'updates delivery and read status by message key id' do
      perform_event(upsert_payload(
                      key: { remoteJid: sender_remote_jid, fromMe: false, id: 'BAE5-status-1' },
                      message: { conversation: 'Waiting for status' }
                    ))
      message = channel.inbox.messages.find_by!(source_id: 'BAE5-status-1')
      expect(message.status).to eq('sent')

      perform_event({
        event: 'messages.update',
        instance: instance_name,
        data: [{ key: { remoteJid: sender_remote_jid, fromMe: true, id: 'BAE5-status-1' }, update: { status: 3 } }]
      }.with_indifferent_access)
      expect(message.reload.status).to eq('delivered')

      perform_event({
        event: 'messages.update',
        instance: instance_name,
        data: { updates: [{ key: { remoteJid: sender_remote_jid, fromMe: true, id: 'BAE5-status-1' }, update: { status: 4 } }] }
      }.with_indifferent_access)
      expect(message.reload.status).to eq('read')
    end
  end

  describe 'connection.update' do
    it 'writes open state and best-effort backfills the phone number and profile name' do
      client = instance_double(Whatsapp::Gateway::Client)
      allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
      instances = [{ 'name' => instance_name, 'connectionStatus' => 'open', 'ownerJid' => sender_remote_jid,
                     'profileName' => 'Support Team' }]
      allow(client).to receive(:fetch_instances).and_return(instances)

      perform_event({
        event: 'connection.update',
        instance: instance_name,
        data: { state: 'open', statusReason: 200 }
      }.with_indifferent_access)

      channel.reload
      expect(channel.provider_connection['state']).to eq('open')
      expect(channel.provider_connection['last_seen_at']).to be_present
      expect(channel.provider_connection['phone_number']).to eq('+447546309637')
      expect(channel.provider_connection['profile_name']).to eq('Support Team')
      expect(channel.phone_number).to eq('+447546309637')
    end

    it 'keeps the state update when fetching instance details fails' do
      client = instance_double(Whatsapp::Gateway::Client)
      allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
      allow(client).to receive(:fetch_instances).and_raise(Whatsapp::Gateway::ClientError, 'gateway down')

      perform_event({
        event: 'connection.update',
        instance: instance_name,
        data: { state: 'open', statusReason: 200 }
      }.with_indifferent_access)

      channel.reload
      expect(channel.provider_connection['state']).to eq('open')
      expect(channel.provider_connection['last_seen_at']).to be_present
    end

    it 'writes close state with last_seen_at' do
      perform_event({
        event: 'connection.update',
        instance: instance_name,
        data: { state: 'close', statusReason: 401 }
      }.with_indifferent_access)

      channel.reload
      expect(channel.provider_connection['state']).to eq('close')
      expect(channel.provider_connection['last_seen_at']).to be_present
    end
  end
end
