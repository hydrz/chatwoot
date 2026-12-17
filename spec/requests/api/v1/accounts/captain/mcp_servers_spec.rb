require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::McpServers', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:url) { 'https://mcp.example.com/mcp' }
  let(:fake_server) do
    FakeMcpServer.new(name: 'Invoicely').tap do |server|
      server.tools = [
        {
          'name' => 'get_customer',
          'title' => 'Get Customer',
          'description' => 'Find a customer',
          'inputSchema' => { 'type' => 'object', 'properties' => { 'email' => { 'type' => 'string' } } }
        }
      ]
    end
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  before do
    stub_request(:post, url).to_rack(fake_server)
  end

  it 'discovers tools without persisting a server and manages approved live tools', :aggregate_failures do
    expect do
      post "/api/v1/accounts/#{account.id}/captain/mcp_servers/discover",
           params: { assistant_id: assistant.id, url: url }, headers: admin.create_new_auth_token, as: :json
    end.not_to change(Captain::McpServer, :count)

    expect(response).to have_http_status(:ok)
    expect(json_response).to include(auth_type: 'none', name: 'Invoicely', url: url)
    expect(json_response[:tools].map { |tool| tool[:name] }).to eq(['get_customer'])

    post "/api/v1/accounts/#{account.id}/captain/mcp_servers",
         params: { assistant_id: assistant.id, mcp_server: { name: 'Invoicely', url: url, auth_type: 'none' } },
         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    server_id = json_response[:id]

    get "/api/v1/accounts/#{account.id}/captain/mcp_servers",
        params: { assistant_id: assistant.id }, headers: admin.create_new_auth_token, as: :json
    expect(json_response[:payload].map { |server| server[:id] }).to include(server_id)

    get "/api/v1/accounts/#{account.id}/captain/mcp_servers/#{server_id}/live_tools",
        params: { assistant_id: assistant.id }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    live_tool = json_response[:payload].first
    expect(live_tool).to include(name: 'get_customer', input_schema: include(type: 'object'))
    expect(json_response[:missing]).to eq([])
    tool_record = Captain::McpTool.find_by!(mcp_server_id: server_id, name: 'get_customer')
    expect(tool_record.captain_name).to eq("mcp_#{server_id}_get_customer")

    post "/api/v1/accounts/#{account.id}/captain/mcp_servers/#{server_id}/approve_tool",
         params: { assistant_id: assistant.id, name: 'get_customer', digest: live_tool[:digest] },
         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(tool_record.reload).to have_attributes(enabled: true, review_state: 'current')
    expect(json_response[:tools].map { |tool| tool[:name] }).to eq(['get_customer'])
  end

  it 'records server errors on live_tools' do
    fake_server.fails = true
    server = create(:captain_mcp_server, assistant: assistant, account: account, url: url)

    get "/api/v1/accounts/#{account.id}/captain/mcp_servers/#{server.id}/live_tools",
        params: { assistant_id: assistant.id }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_response[:error]).to include('HTTP 500')
    expect(server.reload.last_error).to include('HTTP 500')
  end

  it 'builds an OAuth authorization URL and exchanges a code during update' do
    server = create(:captain_mcp_server, assistant: assistant, account: account, url: url, auth_type: 'oauth2',
                                         auth_config: {
                                           'authorization_endpoint' => 'https://auth.example.com/authorize',
                                           'token_endpoint' => 'https://auth.example.com/token',
                                           'client_id' => 'client-1',
                                           'client_secret' => 'secret-1',
                                           'scopes' => %w[read write],
                                           'redirect_uri' => 'https://app.example.com/callback'
                                         })
    stub_request(:post, 'https://auth.example.com/token')
      .to_return(status: 200, body: { access_token: 'token-123', token_type: 'Bearer' }.to_json,
                 headers: { 'Content-Type' => 'application/json' })

    get "/api/v1/accounts/#{account.id}/captain/mcp_servers/#{server.id}/authorization_url",
        params: { assistant_id: assistant.id }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    uri = URI.parse(json_response[:url])
    expect(uri.host).to eq('auth.example.com')
    expect(Rack::Utils.parse_query(uri.query)).to include(
      'client_id' => 'client-1', 'response_type' => 'code', 'scope' => 'read write',
      'redirect_uri' => 'https://app.example.com/callback'
    )

    patch "/api/v1/accounts/#{account.id}/captain/mcp_servers/#{server.id}",
          params: { assistant_id: assistant.id, mcp_server: { code: 'auth-code' } },
          headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(server.reload.oauth_credentials['access_token']).to eq('token-123')
  end
end
