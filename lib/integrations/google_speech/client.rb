require 'base64'
require 'googleauth'
require 'httparty'

class Integrations::GoogleSpeech::Client
  class InvalidCredentials < StandardError; end
  class ApiError < StandardError; end

  RECOGNIZE_URL = 'https://speech.googleapis.com/v1/speech:recognize'.freeze
  SCOPE = ['https://www.googleapis.com/auth/cloud-platform'].freeze
  REQUEST_TIMEOUT_SECONDS = 30

  def self.build(settings)
    settings = {} unless settings.is_a?(Hash)
    credentials = Integrations::GoogleServiceAccountCredentials.for_client(settings['credentials'], fallback_project_id: settings['project_id'])
    raise InvalidCredentials, I18n.t('errors.google_translate.invalid_credentials') unless credentials

    new(credentials)
  end

  def initialize(credentials)
    @credentials = credentials
  end

  def recognize(config:, audio_content:)
    response = HTTParty.post(
      RECOGNIZE_URL,
      headers: {
        'Authorization' => "Bearer #{access_token}",
        'Content-Type' => 'application/json'
      },
      body: {
        config: config,
        audio: { content: Base64.strict_encode64(audio_content) }
      }.to_json,
      timeout: REQUEST_TIMEOUT_SECONDS
    )
    raise ApiError, error_message(response) unless response.success?

    response.parsed_response
  end

  private

  def access_token
    authorizer = Google::Auth::ServiceAccountCredentials.make_creds(
      json_key_io: StringIO.new(@credentials.to_json),
      scope: SCOPE
    )
    authorizer.fetch_access_token!['access_token']
  end

  def error_message(response)
    body = response.parsed_response
    message = body['error']['message'] if body.is_a?(Hash) && body['error'].is_a?(Hash)
    message.presence || response.body.to_s
  end
end
