require 'base64'
require 'httparty'

class Integrations::CloudflareSpeech::Client
  class NotConfigured < StandardError; end
  class ApiError < StandardError; end

  MODEL = '@cf/openai/whisper-large-v3-turbo'.freeze
  REQUEST_TIMEOUT_SECONDS = 30

  def initialize(account_id: ENV.fetch('CLOUDFLARE_ACCOUNT_ID', nil), api_token: ENV.fetch('CLOUDFLARE_API_TOKEN', nil))
    @account_id = account_id.to_s.strip.presence
    @api_token = api_token.to_s.strip.presence
    raise NotConfigured, 'Cloudflare Speech is not configured' if @account_id.blank? || @api_token.blank?
  end

  def recognize(audio_content:, language: nil)
    response = HTTParty.post(
      run_url,
      headers: request_headers,
      body: request_body(audio_content, language),
      timeout: REQUEST_TIMEOUT_SECONDS
    )
    parsed_response = response.parsed_response
    raise ApiError, error_message(response) unless successful_response?(response, parsed_response)

    parsed_result(parsed_response['result'])
  end

  private

  def run_url
    "https://api.cloudflare.com/client/v4/accounts/#{@account_id}/ai/run/#{MODEL}"
  end

  def request_headers
    {
      'Authorization' => "Bearer #{@api_token}",
      'Content-Type' => 'application/json'
    }
  end

  def request_body(audio_content, language)
    payload = { audio: Base64.strict_encode64(audio_content) }
    payload[:language] = language if language.present?
    payload.to_json
  end

  def successful_response?(response, parsed_response)
    response.success? && parsed_response.is_a?(Hash) && parsed_response['success'] != false
  end

  def parsed_result(result)
    result = {} unless result.is_a?(Hash)
    {
      text: result['text'].to_s,
      language: result.dig('transcription_info', 'language').presence
    }
  end

  def error_message(response)
    body = response.parsed_response
    errors = body['errors'] if body.is_a?(Hash)
    messages = Array(errors).filter_map { |error| error['message'].presence if error.is_a?(Hash) }
    messages.join('; ').presence || response.body.to_s
  end
end
