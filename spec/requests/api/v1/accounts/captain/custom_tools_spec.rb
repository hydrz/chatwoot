require 'rails_helper'
require 'resolv'

RSpec.describe 'Api::V1::Accounts::Captain::CustomTools', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
  end

  it 'creates and lists custom tools' do
    expect do
      post "/api/v1/accounts/#{account.id}/captain/custom_tools",
           params: {
             assistant_id: assistant.id,
             custom_tool: {
               title: 'Order Lookup',
               description: 'Looks up orders',
               endpoint_url: 'https://api.example.com/orders',
               http_method: 'GET',
               auth_type: 'none',
               param_schema: [{ name: 'order_id', type: 'string', description: 'Order ID', required: true }]
             }
           },
           headers: admin.create_new_auth_token,
           as: :json
    end.to change(Captain::CustomTool, :count).by(1)

    expect(response).to have_http_status(:ok)
    tool_id = json_response[:id]
    expect(json_response).to include(slug: 'custom_order_lookup', assistant_id: assistant.id, enabled: true)

    get "/api/v1/accounts/#{account.id}/captain/custom_tools",
        params: { assistant_id: assistant.id }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(json_response[:payload].map { |tool| tool[:id] }).to include(tool_id)
    expect(json_response[:meta]).to include(custom_count: 1, installed_count: 0)
  end

  it 'updates and deletes a custom tool' do
    tool = create(:captain_custom_tool, account: account, assistant: assistant)

    patch "/api/v1/accounts/#{account.id}/captain/custom_tools/#{tool.id}",
          params: { assistant_id: assistant.id, custom_tool: { enabled: false } },
          headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(tool.reload).not_to be_enabled

    expect do
      delete "/api/v1/accounts/#{account.id}/captain/custom_tools/#{tool.id}",
             headers: admin.create_new_auth_token, as: :json
    end.to change(Captain::CustomTool, :count).by(-1)
    expect(response).to have_http_status(:no_content)
  end

  it 'tests an unsaved tool definition against an HTTP endpoint' do
    stub = stub_request(:get, 'https://api.example.com/status')
           .to_return(status: 200, body: '{"status":"ok"}')

    post "/api/v1/accounts/#{account.id}/captain/custom_tools/test",
         params: {
           assistant_id: assistant.id,
           custom_tool: {
             title: 'Status',
             endpoint_url: 'https://api.example.com/status',
             http_method: 'GET',
             auth_type: 'none'
           }
         },
         headers: admin.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response).to include(status: 200, body: '{"status":"ok"}')
    expect(stub).to have_been_requested
  end

  it 'returns an error for a private-network test URL instead of a 500' do
    post "/api/v1/accounts/#{account.id}/captain/custom_tools/test",
         params: {
           assistant_id: assistant.id,
           custom_tool: {
             title: 'Internal',
             endpoint_url: 'http://127.0.0.1/secret',
             http_method: 'GET',
             auth_type: 'none'
           }
         },
         headers: admin.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_response[:error]).to be_present
  end
end
