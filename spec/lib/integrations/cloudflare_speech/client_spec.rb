require 'rails_helper'

RSpec.describe Integrations::CloudflareSpeech::Client do
  let(:credentials) do
    {
      CLOUDFLARE_ACCOUNT_ID: 'account-123',
      CLOUDFLARE_API_TOKEN: 'token-456'
    }
  end

  describe '#initialize' do
    it 'raises NotConfigured when account id or token is missing' do
      [
        { CLOUDFLARE_ACCOUNT_ID: nil, CLOUDFLARE_API_TOKEN: 'token-456' },
        { CLOUDFLARE_ACCOUNT_ID: 'account-123', CLOUDFLARE_API_TOKEN: nil }
      ].each do |env|
        with_modified_env(env) do
          expect { described_class.new }.to raise_error(described_class::NotConfigured)
        end
      end
    end
  end

  describe '#recognize' do
    it 'sends the audio and language hint and parses text and language from the response' do
      response = instance_double(
        HTTParty::Response,
        success?: true,
        parsed_response: {
          'success' => true,
          'result' => {
            'text' => 'Hello world',
            'transcription_info' => { 'language' => 'en' }
          }
        }
      )

      with_modified_env(credentials) do
        allow(HTTParty).to receive(:post).and_return(response)

        result = described_class.new.recognize(audio_content: 'ogg-bytes', language: 'en')

        expect(HTTParty).to have_received(:post).with(
          'https://api.cloudflare.com/client/v4/accounts/account-123/ai/run/@cf/openai/whisper-large-v3-turbo',
          headers: {
            'Authorization' => 'Bearer token-456',
            'Content-Type' => 'application/json'
          },
          body: { audio: Base64.strict_encode64('ogg-bytes'), language: 'en' }.to_json,
          timeout: 30
        )
        expect(result).to eq(text: 'Hello world', language: 'en')
      end
    end

    it 'omits the language key when no language hint is given' do
      response = instance_double(
        HTTParty::Response,
        success?: true,
        parsed_response: {
          'success' => true,
          'result' => {
            'text' => 'Hola',
            'transcription_info' => { 'language' => 'es' }
          }
        }
      )

      with_modified_env(credentials) do
        allow(HTTParty).to receive(:post).and_return(response)

        result = described_class.new.recognize(audio_content: 'ogg-bytes')

        expect(HTTParty).to have_received(:post).with(
          'https://api.cloudflare.com/client/v4/accounts/account-123/ai/run/@cf/openai/whisper-large-v3-turbo',
          headers: {
            'Authorization' => 'Bearer token-456',
            'Content-Type' => 'application/json'
          },
          body: { audio: Base64.strict_encode64('ogg-bytes') }.to_json,
          timeout: 30
        )
        expect(result).to eq(text: 'Hola', language: 'es')
      end
    end

    it 'raises ApiError with the Cloudflare error messages when success is false' do
      response = instance_double(
        HTTParty::Response,
        success?: true,
        parsed_response: {
          'success' => false,
          'errors' => [
            { 'code' => 1000, 'message' => 'Invalid input' },
            { 'code' => 1001, 'message' => 'Audio too short' }
          ]
        },
        body: '{"success":false}'
      )

      with_modified_env(credentials) do
        allow(HTTParty).to receive(:post).and_return(response)

        expect { described_class.new.recognize(audio_content: 'ogg-bytes') }
          .to raise_error(described_class::ApiError, 'Invalid input; Audio too short')
      end
    end

    it 'raises ApiError when the HTTP request is not successful' do
      response = instance_double(
        HTTParty::Response,
        success?: false,
        parsed_response: { 'success' => false, 'errors' => [{ 'message' => 'Unauthorized' }] },
        body: '{"success":false}'
      )

      with_modified_env(credentials) do
        allow(HTTParty).to receive(:post).and_return(response)

        expect { described_class.new.recognize(audio_content: 'ogg-bytes') }
          .to raise_error(described_class::ApiError, 'Unauthorized')
      end
    end
  end
end
