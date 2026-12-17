class Captain::McpServerDiscoveryService
  def initialize(account:, params:)
    @account = account
    @params = params.respond_to?(:to_h) ? params.to_h.symbolize_keys : {}
  end

  def perform
    temp_server = build_temporary_server
    client = Captain::McpClient.new(temp_server)
    raw_tools = client.list_tools
    discovery_payload(temp_server, client, raw_tools)
  rescue Captain::McpClient::UnauthorizedError => e
    raise if token.present?

    discovery_auth_payload(temp_server, e)
  end

  private

  def url
    @params[:url].to_s
  end

  def token
    @params[:token].presence
  end

  def auth_header
    @params[:auth_header].presence
  end

  def build_temporary_server
    host = URI.parse(url).host.presence || url
    server = Captain::McpServer.new(
      account: @account,
      name: host,
      url: url,
      auth_type: temporary_auth_type,
      auth_header: auth_header,
      auth_config: temporary_auth_config
    )
    server.assistant = @account.captain_assistants.find_by(id: @params[:assistant_id]) if @params[:assistant_id].present?
    server
  rescue URI::InvalidURIError
    build_invalid_uri_server
  end

  def build_invalid_uri_server
    server = Captain::McpServer.new(account: @account, name: url, url: url)
    server.assistant = @account.captain_assistants.find_by(id: @params[:assistant_id]) if @params[:assistant_id].present?
    server
  end

  def temporary_auth_type
    return 'none' if token.blank?
    return 'api_key' if auth_header.present?

    'bearer'
  end

  def temporary_auth_config
    return {} if token.blank?

    { 'token' => token, 'key' => token, 'name' => auth_header }.compact
  end

  def discovery_auth_payload(server, error)
    auth_type = error.challenge.to_s.match?(/oauth|resource_metadata/i) ? 'oauth' : 'token'
    { auth_type: auth_type, name: server.name, url: server.url, tools: [] }
  end

  def discovery_payload(server, client, raw_tools)
    tools = tool_payloads(raw_tools)
    {
      auth_type: display_auth_type(server.auth_type),
      name: client.server_info['name'].presence || server.name,
      url: server.url,
      tools: tools,
      payload: tools
    }
  end

  def tool_payloads(raw_tools)
    normalizer = Captain::McpToolSynchronizer.new(server: temporary_server_for_normalizer)
    raw_tools.filter_map do |raw_tool|
      definition = normalizer.normalize_definition(raw_tool)
      next unless definition

      tool_payload(definition)
    end
  end

  def temporary_server_for_normalizer
    Captain::McpServer.new(account: @account)
  end

  def tool_payload(definition)
    {
      name: definition['name'],
      title: definition['title'],
      description: definition['description'],
      input_schema: definition['input_schema'],
      read_only: definition['read_only'],
      digest: Captain::McpToolSynchronizer.digest_for(definition)
    }
  end

  def display_auth_type(auth_type)
    return 'none' if token.blank?
    return 'oauth' if auth_type == 'oauth2'

    'token'
  end
end
