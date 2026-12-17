require 'rails_helper'

RSpec.describe Captain::McpClient, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:url) { 'https://mcp.example.com/mcp' }

  def build_server(**attrs)
    build(:captain_mcp_server, assistant: assistant, account: account, url: url, **attrs)
  end

  it 'initializes, reuses the session id, and lists/calls tools' do
    requests = []
    stub_request(:post, url).to_return do |request|
      requests << request
      body = JSON.parse(request.body)
      response_body = case body['method']
                      when 'initialize'
                        { jsonrpc: '2.0', id: body['id'], result: { serverInfo: { name: 'Demo' } } }
                      when 'tools/list'
                        { jsonrpc: '2.0', id: body['id'], result: { tools: [{ name: 'echo' }] } }
                      when 'tools/call'
                        { jsonrpc: '2.0', id: body['id'], result: { content: [{ type: 'text', text: 'Echo result' }] } }
                      end
      headers = { 'Content-Type' => 'application/json' }
      headers['Mcp-Session-Id'] = 'session-1' if body['method'] == 'initialize'
      status = body['method'] == 'notifications/initialized' ? 202 : 200
      { status: status, headers: headers, body: response_body ? JSON.generate(response_body) : '' }
    end
    client = described_class.new(build_server)

    tools = client.list_tools
    result = client.call_tool('echo', { 'message' => 'hi' })

    expect(tools.map { |tool| tool['name'] }).to eq(['echo'])
    expect(result).to eq('Echo result')
    expect(client.server_info['name']).to eq('Demo')
    tools_list_request = requests.find { |request| JSON.parse(request.body)['method'] == 'tools/list' }
    expect(tools_list_request.headers['Mcp-Session-Id']).to eq('session-1')
  end

  it 'injects bearer, api_key, and oauth2 credentials' do
    fake = FakeMcpServer.new(name: 'Secured')
    fake.tools = [{ 'name' => 'ping' }]
    fake.token = 'secret-token'
    stub_request(:post, url).to_rack(fake)

    bearer_client = described_class.new(build_server(auth_type: 'bearer', auth_config: { 'token' => 'secret-token' }))
    expect(bearer_client.list_tools.map { |tool| tool['name'] }).to eq(['ping'])

    fake.auth_header = 'X-API-Key'
    api_key_client = described_class.new(
      build_server(auth_type: 'api_key', auth_header: 'X-API-Key', auth_config: { 'key' => 'secret-token' })
    )
    expect(api_key_client.list_tools.map { |tool| tool['name'] }).to eq(['ping'])

    fake.auth_header = nil
    oauth_client = described_class.new(
      build_server(auth_type: 'oauth2', oauth_credentials: { 'access_token' => 'secret-token' })
    )
    expect(oauth_client.list_tools.map { |tool| tool['name'] }).to eq(['ping'])
  end

  it 'raises a descriptive error on server failures' do
    stub_request(:post, url).to_return(status: 500, body: 'boom')
    client = described_class.new(build_server)

    expect { client.list_tools }.to raise_error(Captain::McpClient::Error, /HTTP 500/)
  end
end
