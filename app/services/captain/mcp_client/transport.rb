require 'json'
require 'net/http'
require 'uri'

class Captain::McpClient::Transport
  TIMEOUT = 10

  def initialize(server)
    @server = server
    @session_id = nil
  end

  def post_json(payload, protocol_version: nil)
    response = perform_request(payload, protocol_version)
    parse_response(response)
  end

  private

  def perform_request(payload, protocol_version)
    uri = build_uri
    http = build_http(uri)
    request = build_request(uri, payload, protocol_version)
    response = http.request(request)
    capture_session(response)
    handle_response(response)
  rescue Net::OpenTimeout, Net::ReadTimeout, ::Timeout::Error
    raise Captain::McpClient::Error, 'MCP request timed out'
  rescue SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
    raise Captain::McpClient::Error, "MCP connection failed: #{e.message}"
  rescue URI::InvalidURIError => e
    raise Captain::McpClient::Error, "Invalid MCP server URL: #{e.message}"
  end

  def build_request(uri, payload, protocol_version)
    request = Net::HTTP::Post.new(uri.request_uri)
    request['Content-Type'] = 'application/json'
    request['Accept'] = 'application/json, text/event-stream'
    request['MCP-Protocol-Version'] = protocol_version if protocol_version.present?
    request['Mcp-Session-Id'] = @session_id if @session_id.present?
    auth_headers.each { |name, value| request[name] = value }
    request.body = JSON.generate(payload)
    request
  end

  def build_uri
    uri = URI.parse(@server.url.to_s)
    raise Captain::McpClient::Error, 'Invalid MCP server URL' unless %w[http https].include?(uri.scheme) && uri.host.present?

    uri
  end

  def build_http(uri)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = TIMEOUT
    http.read_timeout = TIMEOUT
    http.write_timeout = TIMEOUT if http.respond_to?(:write_timeout=)
    http
  end

  def handle_response(response)
    status = response.code.to_i
    raise unauthorized_error(response) if status == 401
    raise Captain::McpClient::Error, "MCP server returned HTTP #{status}: #{response.body.to_s.truncate(200)}" if status >= 400

    response
  end

  def unauthorized_error(response)
    Captain::McpClient::UnauthorizedError.new('MCP server rejected the credentials',
                                              challenge: response['WWW-Authenticate'])
  end

  def capture_session(response)
    session_id = response['Mcp-Session-Id'].presence || response['mcp-session-id'].presence
    @session_id = session_id if session_id.present?
  end

  def parse_response(response)
    body = response.body.to_s
    return {} if body.strip.empty?

    content_type = response['Content-Type'].to_s
    content_type.include?('text/event-stream') ? parse_event_stream(body) : JSON.parse(body)
  rescue JSON::ParserError => e
    raise Captain::McpClient::Error, "MCP server returned invalid JSON: #{e.message}"
  end

  def parse_event_stream(body)
    events = []
    data_lines = []
    body.each_line do |line|
      if line.start_with?('data:')
        data_lines << line.sub(/\Adata:\s?/, '').strip
      elsif line.strip.empty? && data_lines.any?
        events << JSON.parse(data_lines.join("\n"))
        data_lines = []
      end
    end
    events << JSON.parse(data_lines.join("\n")) if data_lines.any?
    select_rpc_event(events)
  rescue JSON::ParserError => e
    raise Captain::McpClient::Error, "MCP server returned invalid event stream: #{e.message}"
  end

  def select_rpc_event(events)
    events.reverse.find { |event| event.is_a?(Hash) && (event.key?('result') || event.key?('error')) } ||
      events.last || {}
  end

  def auth_headers
    config = hash_value(@server.auth_config)
    credentials = hash_value(@server.oauth_credentials)
    case @server.auth_type.to_s
    when 'bearer' then bearer_headers(config, credentials)
    when 'api_key' then api_key_headers(config)
    when 'oauth2' then oauth_headers(config, credentials)
    else {}
    end
  end

  def bearer_headers(config, credentials)
    token = config['token'].presence || config['access_token'].presence || config['api_key'].presence ||
            config['value'].presence || credentials['access_token'].presence
    token.present? ? { 'Authorization' => "Bearer #{token}" } : {}
  end

  def api_key_headers(config)
    header = @server.auth_header.presence || config['name'].presence || 'X-API-Key'
    value = config['key'].presence || config['token'].presence || config['api_key'].presence || config['value'].presence
    value.present? ? { header => value } : {}
  end

  def oauth_headers(config, credentials)
    token = credentials['access_token'].presence || config['access_token'].presence
    token.present? ? { 'Authorization' => "Bearer #{token}" } : {}
  end

  def hash_value(value)
    return {} if value.blank?

    hash = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    hash.stringify_keys
  rescue StandardError
    {}
  end
end
