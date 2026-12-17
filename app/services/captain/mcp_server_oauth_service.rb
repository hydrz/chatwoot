class Captain::McpServerOauthService
  class Error < StandardError; end

  TIMEOUT = Captain::McpClient::TIMEOUT

  def initialize(server:)
    @server = server
  end

  def authorization_url
    raise Error, I18n.t('captain.mcp_server.not_oauth') unless @server.oauth2?

    config = server_config
    endpoint = config['authorization_endpoint'].presence
    raise Error, 'Missing authorization endpoint' if endpoint.blank?

    build_authorization_url(config, endpoint).to_s
  rescue URI::InvalidURIError => e
    raise Error, e.message
  end

  def exchange_code!(code, attrs = {})
    config = server_config.merge(normalize_hash(attrs['auth_config']))
    endpoint = config['token_endpoint'].presence
    raise Error, 'Missing token endpoint' if endpoint.blank?

    payload = request_token(endpoint, code, config)
    credentials = @server.oauth_credentials.to_h.stringify_keys.merge(payload.stringify_keys)
    @server.update!(oauth_credentials: credentials, status: 'active', last_error: nil)
  end

  private

  def server_config
    @server.auth_config.to_h.stringify_keys
  end

  def build_authorization_url(config, endpoint)
    uri = URI.parse(endpoint)
    query = Rack::Utils.parse_query(uri.query)
    query['response_type'] = 'code'
    query['client_id'] = config['client_id'] if config['client_id'].present?
    query['redirect_uri'] = config['redirect_uri'].presence || default_redirect_uri
    assign_scope(query, config)
    query['state'] = config['state'].presence || "#{@server.id}:#{SecureRandom.hex(8)}"
    uri.query = URI.encode_www_form(query)
    uri
  end

  def assign_scope(query, config)
    scopes = config['scopes'] || config['scope']
    query['scope'] = scopes.is_a?(Array) ? scopes.join(' ') : scopes.to_s if scopes.present?
  end

  def request_token(endpoint, code, config)
    response = HTTParty.post(
      endpoint,
      body: token_request_body(code, config).compact,
      headers: { 'Accept' => 'application/json' },
      timeout: TIMEOUT
    )
    payload = parse_token_response(response)
    token = payload['access_token'].presence
    raise Error, 'Token exchange did not return an access token' if token.blank?

    payload
  rescue HTTParty::Error, Net::OpenTimeout, Net::ReadTimeout, ::Timeout::Error, SocketError, JSON::ParserError => e
    raise Error, "Token exchange failed: #{e.message}"
  end

  def token_request_body(code, config)
    {
      grant_type: 'authorization_code',
      code: code,
      client_id: config['client_id'],
      client_secret: config['client_secret'],
      redirect_uri: config['redirect_uri'].presence || default_redirect_uri
    }
  end

  def parse_token_response(response)
    payload = response.parsed_response
    payload = JSON.parse(response.body.to_s) if payload.is_a?(String)
    raise Error, "Token exchange failed: HTTP #{response.code}" unless response.success? && payload.is_a?(Hash)

    payload
  end

  def default_redirect_uri
    "#{GlobalConfig.get('FRONTEND_URL')}/app/accounts/#{@server.account_id}/captain/tools/mcp"
  end

  def normalize_hash(value)
    return {} unless value.respond_to?(:to_h)

    value.to_h.deep_stringify_keys
  rescue StandardError
    {}
  end
end
