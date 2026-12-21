class Whatsapp::Gateway::Client
  TIMEOUT_SECONDS = 15
  DEFAULT_HEADERS = { 'Accept' => 'application/json', 'Content-Type' => 'application/json' }.freeze
  ERROR_BODY_LIMIT = 300

  class << self
    def configured?
      base_url.present? && api_key.present?
    end

    def base_url
      ENV.fetch('WHATSAPP_GATEWAY_URL', nil).to_s.strip
    end

    def api_key
      ENV.fetch('WHATSAPP_GATEWAY_API_KEY', nil).to_s.strip
    end
  end

  def health
    request(:get, '/')
  end

  def fetch_instances
    request(:get, '/instance/fetchInstances')
  end

  def create_instance(name)
    payload = { instanceName: name, integration: 'WHATSAPP-BAILEYS', qrcode: true }
    request(:post, '/instance/create', body: payload)
  end

  def fetch_qr(name)
    request(:get, "/instance/connect/#{encoded_name(name)}")
  end

  def connection_state(name)
    request(:get, "/instance/connectionState/#{encoded_name(name)}")
  end

  def set_webhook(name, url, events, base64: false)
    payload = {
      webhook: {
        enabled: true,
        url: url,
        byEvents: false,
        base64: base64,
        events: events
      }
    }
    request(:post, "/webhook/set/#{encoded_name(name)}", body: payload)
  end

  def get_media_base64(name, message_record)
    payload = { message: message_record, convertToMp4: false }
    request(:post, "/chat/getBase64FromMediaMessage/#{encoded_name(name)}", body: payload)
  end

  def send_text(name, jid, text, quoted_external_id = nil)
    payload = { number: jid, text: text }
    payload[:quoted] = { key: { id: quoted_external_id } } if quoted_external_id.present?
    request(:post, "/message/sendText/#{encoded_name(name)}", body: payload)
  end

  def send_media(name, jid, media_attributes)
    payload = {
      number: jid,
      mediatype: media_attributes[:mediatype],
      mimetype: media_attributes[:mimetype],
      media: media_attributes[:media],
      caption: media_attributes[:caption],
      fileName: media_attributes[:file_name]
    }.compact
    request(:post, "/message/sendMedia/#{encoded_name(name)}", body: payload)
  end

  def restart_instance(name)
    request(:post, "/instance/restart/#{encoded_name(name)}", body: {})
  end

  def logout_instance(name)
    logout_result = request(:delete, "/instance/logout/#{encoded_name(name)}")
    delete_result = request(:delete, "/instance/delete/#{encoded_name(name)}")
    { 'logout' => logout_result, 'delete' => delete_result }
  end

  private

  def request(method, path, body: nil)
    raise Whatsapp::Gateway::ClientError, 'not configured' unless self.class.configured?

    response = perform_request(method, path, body)
    raise error_for(response) unless response.success?

    parse_response(response)
  end

  def perform_request(method, path, body)
    options = { headers: request_headers, timeout: TIMEOUT_SECONDS }
    options[:body] = body.to_json unless body.nil?
    HTTParty.public_send(method, endpoint(path), options)
  rescue HTTParty::Error, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError => e
    raise Whatsapp::Gateway::ClientError, "WhatsApp gateway request failed: #{e.class}"
  end

  def error_for(response)
    summary = response.body.to_s.strip[0, ERROR_BODY_LIMIT]
    message = "WhatsApp gateway request failed with status #{response.code}"
    message = "#{message}: #{summary}" if summary.present?
    Whatsapp::Gateway::ClientError.new(message, status: response.code, body: summary)
  end

  def parse_response(response)
    return {} if response.body.blank?

    JSON.parse(response.body)
  rescue JSON::ParserError
    raise Whatsapp::Gateway::ClientError, 'WhatsApp gateway returned an invalid JSON response'
  end

  def endpoint(path)
    "#{self.class.base_url.sub(%r{/+\z}, '')}#{path}"
  end

  def encoded_name(name)
    ERB::Util.url_encode(name.to_s)
  end

  def request_headers
    DEFAULT_HEADERS.merge('apikey' => self.class.api_key)
  end
end
