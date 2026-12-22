class Whatsapp::Funnel::PlatformClient
  TIMEOUT_SECONDS = 10
  ERROR_BODY_LIMIT = 300
  DEFAULT_HEADERS = {
    'Accept' => 'application/json',
    'Content-Type' => 'application/json'
  }.freeze

  def initialize(base_url: Whatsapp::Funnel::Config.platform_url, service_key: Whatsapp::Funnel::Config.service_key)
    @base_url = base_url.to_s.strip
    @service_key = service_key.to_s.strip
  end

  def intake(phone:, chatwoot_conversation_id:, chatwoot_contact_id:, **options)
    post(
      '/api/v1/whatsapp-funnel/intake',
      {
        phone: phone,
        chatwootConversationId: chatwoot_conversation_id,
        chatwootContactId: chatwoot_contact_id,
        refCode: options[:ref_code],
        campaign: options[:campaign],
        firstMessage: options[:first_message]
      }
    )
  end

  def issue_link_token(customer_id:, ref_code: nil, campaign: nil, source: 'wa_ref')
    post(
      '/api/v1/whatsapp-funnel/link-tokens',
      {
        customerId: customer_id,
        source: source,
        refCode: ref_code,
        campaign: campaign
      }
    )
  end

  def record_step(chatwoot_conversation_id:, step:, payload: {})
    post(
      '/api/v1/whatsapp-funnel/steps',
      {
        chatwootConversationId: chatwoot_conversation_id,
        step: step.to_s,
        payload: payload
      }
    )
  end

  private

  def post(path, body)
    raise Whatsapp::Funnel::PlatformError, 'Amivalis funnel service key is not configured' if @service_key.blank?

    response = perform_post(path, body)
    raise error_for(response) unless response.success?

    parse_response(response)
  end

  def perform_post(path, body)
    HTTParty.post(
      endpoint(path),
      headers: request_headers,
      body: body.to_json,
      timeout: TIMEOUT_SECONDS
    )
  rescue HTTParty::Error, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise Whatsapp::Funnel::PlatformError, "Amivalis platform request failed: #{e.class}"
  end

  def error_for(response)
    summary = response.body.to_s.strip[0, ERROR_BODY_LIMIT]
    message = "Amivalis platform request failed with status #{response.code}"
    message = "#{message}: #{summary}" if summary.present?
    Whatsapp::Funnel::PlatformError.new(message, status: response.code, body: summary)
  end

  def parse_response(response)
    return {} if response.body.blank?

    JSON.parse(response.body)
  rescue JSON::ParserError
    raise Whatsapp::Funnel::PlatformError, 'Amivalis platform returned an invalid JSON response'
  end

  def endpoint(path)
    "#{@base_url.sub(%r{/+\z}, '')}#{path}"
  end

  def request_headers
    DEFAULT_HEADERS.merge('x-service-key' => @service_key)
  end
end
