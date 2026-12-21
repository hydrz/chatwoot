require 'rails_helper'

RSpec.describe Whatsapp::Gateway::Client do
  let(:base_url) { 'http://gateway.test' }
  let(:api_key) { 'gateway-test-key' }
  let(:client) { described_class.new }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

  around do |example|
    with_modified_env(WHATSAPP_GATEWAY_URL: base_url, WHATSAPP_GATEWAY_API_KEY: api_key) do
      example.run
    end
  end

  describe '.configured?' do
    it 'is true when both the URL and API key are set' do
      expect(described_class.configured?).to be(true)
    end

    it 'is false when the URL or API key is missing' do
      with_modified_env(WHATSAPP_GATEWAY_URL: nil) do
        expect(described_class.configured?).to be(false)
      end

      with_modified_env(WHATSAPP_GATEWAY_API_KEY: nil) do
        expect(described_class.configured?).to be(false)
      end
    end
  end

  describe '#health' do
    it 'returns the parsed health response' do
      stub_request(:get, "#{base_url}/")
        .with(headers: { 'apikey' => api_key })
        .to_return(
          status: 200,
          body: { status: 'ok', version: '2.3.8' }.to_json,
          headers: json_headers
        )

      expect(client.health).to eq('status' => 'ok', 'version' => '2.3.8')
    end

    it 'raises a client error when the gateway is not configured' do
      with_modified_env(WHATSAPP_GATEWAY_URL: nil, WHATSAPP_GATEWAY_API_KEY: nil) do
        expect { client.health }.to raise_error(Whatsapp::Gateway::ClientError, 'not configured')
      end
    end

    it 'raises a client error with the status and body summary for non-2xx responses' do
      stub_request(:get, "#{base_url}/").to_return(status: 503, body: 'gateway unavailable')

      expect { client.health }.to raise_error(Whatsapp::Gateway::ClientError) do |error|
        expect(error.status).to eq(503)
        expect(error.body).to include('gateway unavailable')
        expect(error.message).to include('503')
        expect(error.message).to include('gateway unavailable')
      end
    end
  end

  describe '#create_instance' do
    it 'posts the instance name and Baileys integration with the api key header' do
      stub_request(:post, "#{base_url}/instance/create")
        .to_return(
          status: 201,
          body: { instance: { instanceName: 'acct1-inbox2-abc123' } }.to_json,
          headers: json_headers
        )

      result = client.create_instance('acct1-inbox2-abc123')

      expect(result).to eq('instance' => { 'instanceName' => 'acct1-inbox2-abc123' })
      expect(
        a_request(:post, "#{base_url}/instance/create")
          .with(
            headers: { 'apikey' => api_key, 'Content-Type' => 'application/json' },
            body: { instanceName: 'acct1-inbox2-abc123', integration: 'WHATSAPP-BAILEYS', qrcode: true }.to_json
          )
      ).to have_been_made.once
    end
  end

  describe '#send_text' do
    it 'includes the quoted message reference when a quoted external id is provided' do
      stub_request(:post, "#{base_url}/message/sendText/inst-1")
        .to_return(
          status: 201,
          body: { key: { id: 'sent-id' } }.to_json,
          headers: json_headers
        )

      client.send_text('inst-1', '441234567890@s.whatsapp.net', 'Hello', 'quoted-id')

      expect(
        a_request(:post, "#{base_url}/message/sendText/inst-1")
          .with(body: { number: '441234567890@s.whatsapp.net', text: 'Hello',
                        quoted: { key: { id: 'quoted-id' } } }.to_json)
      ).to have_been_made.once
    end
  end

  describe '#send_media' do
    it 'sends media attributes including mimetype' do
      stub_request(:post, "#{base_url}/message/sendMedia/inst-1")
        .to_return(
          status: 201,
          body: { key: { id: 'media-id' } }.to_json,
          headers: json_headers
        )

      client.send_media('inst-1', '441234567890@s.whatsapp.net', {
                          mediatype: 'image',
                          mimetype: 'image/png',
                          media: 'aGVsbG8=',
                          caption: 'Look at this',
                          file_name: 'photo.png'
                        })

      expect(
        a_request(:post, "#{base_url}/message/sendMedia/inst-1")
          .with(body: { number: '441234567890@s.whatsapp.net', mediatype: 'image', mimetype: 'image/png',
                        media: 'aGVsbG8=', caption: 'Look at this', fileName: 'photo.png' }.to_json)
      ).to have_been_made.once
    end
  end

  describe '#set_webhook' do
    it 'defaults webhook base64 to false and sends the Evolution webhook keys' do
      stub_request(:post, "#{base_url}/webhook/set/inst-1")
        .to_return(status: 200, body: {}.to_json, headers: json_headers)

      client.set_webhook('inst-1', 'http://rails.test/webhook', %w[MESSAGES_UPSERT])

      expect(
        a_request(:post, "#{base_url}/webhook/set/inst-1")
          .with(
            headers: { 'apikey' => api_key, 'Content-Type' => 'application/json' },
            body: {
              webhook: {
                enabled: true,
                url: 'http://rails.test/webhook',
                byEvents: false,
                base64: false,
                events: %w[MESSAGES_UPSERT]
              }
            }.to_json
          )
      ).to have_been_made.once
    end

    it 'sets base64 when base64 is true' do
      stub_request(:post, "#{base_url}/webhook/set/inst-1")
        .to_return(status: 200, body: {}.to_json, headers: json_headers)

      client.set_webhook('inst-1', 'http://rails.test/webhook', %w[MESSAGES_UPSERT], base64: true)

      expect(
        a_request(:post, "#{base_url}/webhook/set/inst-1").with do |request|
          JSON.parse(request.body).dig('webhook', 'base64') == true
        end
      ).to have_been_made.once
    end
  end

  describe '#get_media_base64' do
    it 'posts the message record and convertToMp4 flag and returns the parsed response' do
      stub_request(:post, "#{base_url}/chat/getBase64FromMediaMessage/inst-1")
        .to_return(
          status: 200,
          body: { base64: 'aGVsbG8=', mimetype: 'image/jpeg' }.to_json,
          headers: json_headers
        )
      message_record = { key: { id: 'msg-1' }, message: { imageMessage: { mimetype: 'image/jpeg' } } }

      result = client.get_media_base64('inst-1', message_record)

      expect(result).to eq('base64' => 'aGVsbG8=', 'mimetype' => 'image/jpeg')
      expect(
        a_request(:post, "#{base_url}/chat/getBase64FromMediaMessage/inst-1")
          .with(
            headers: { 'apikey' => api_key, 'Content-Type' => 'application/json' },
            body: { message: message_record, convertToMp4: false }.to_json
          )
      ).to have_been_made.once
    end
  end
end
