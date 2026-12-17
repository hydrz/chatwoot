class Captain::McpClient
  class Error < StandardError; end

  class UnauthorizedError < Error
    attr_reader :challenge

    def initialize(message, challenge: nil)
      super(message)
      @challenge = challenge
    end
  end

  class RpcError < Error
    attr_reader :code

    def initialize(message, code: nil)
      super(message)
      @code = code
    end
  end

  PROTOCOL_VERSION = '2025-06-18'.freeze
  TIMEOUT = 10
  CLIENT_INFO = { 'name' => 'chatwoot-captain', 'version' => '1.0' }.freeze

  attr_reader :server_info

  def initialize(server)
    @server = server
    @request_id = 0
    @initialized = false
    @server_info = {}
    @transport = Captain::McpClient::Transport.new(server)
  end

  def initialize_connection
    return if @initialized

    perform_initialize
  end

  def list_tools
    ensure_initialized
    result = rpc('tools/list', {})
    Array(result && result['tools'])
  end

  def call_tool(name, arguments = {})
    ensure_initialized
    result = rpc('tools/call', { 'name' => name.to_s, 'arguments' => arguments || {} })
    text = tool_result_text(result)
    raise Error, text if result.is_a?(Hash) && result['isError']

    text
  end

  private

  def ensure_initialized
    initialize_connection unless @initialized
  end

  def perform_initialize
    result = rpc('initialize', initialize_params)
    @server_info = result['serverInfo'] || {} if result.is_a?(Hash)
    @initialized = true
    send_initialized_notification
  rescue RpcError => e
    raise unless method_not_found?(e)

    fallback_discover
  end

  def fallback_discover
    result = rpc('server/discover', {})
    @server_info = result['serverInfo'] || {} if result.is_a?(Hash)
    @initialized = true
  rescue RpcError => e
    raise unless method_not_found?(e)

    @initialized = true
  end

  def send_initialized_notification
    @transport.post_json({ 'jsonrpc' => '2.0', 'method' => 'notifications/initialized' },
                         protocol_version: PROTOCOL_VERSION)
  rescue Error
    nil
  end

  def method_not_found?(error)
    error.code == -32_601 || error.message.to_s.match?(/method.*not found/i)
  end

  def rpc(method, params)
    @request_id += 1
    payload = { 'jsonrpc' => '2.0', 'id' => @request_id, 'method' => method, 'params' => params }
    body = @transport.post_json(payload, protocol_version: @initialized ? PROTOCOL_VERSION : nil)
    parse_rpc_body(body)
  end

  def parse_rpc_body(body)
    return nil unless body.is_a?(Hash)
    return body['result'] unless body['error']

    error = body['error'] || {}
    raise RpcError.new(error['message'].to_s.presence || 'MCP JSON-RPC error', code: error['code'])
  end

  def initialize_params
    {
      'protocolVersion' => PROTOCOL_VERSION,
      'capabilities' => {},
      'clientInfo' => CLIENT_INFO
    }
  end

  def tool_result_text(result)
    return '' if result.nil?
    return result.to_s unless result.is_a?(Hash)

    content = result['content']
    return content if content.is_a?(String)
    return content_text(content) if content.is_a?(Array)

    result.to_json
  end

  def content_text(content)
    content.filter_map { |item| item['text'] if item.is_a?(Hash) && item['text'].present? }.join("\n")
  end
end
