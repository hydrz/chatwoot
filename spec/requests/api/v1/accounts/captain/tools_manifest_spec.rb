require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::ToolsManifest', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:source) { 'chatwoot/tools/shopify' }
  let(:revision) { 'a' * 40 }
  let(:manifest) do
    {
      name: 'Shopify Tools',
      description: 'Look up Shopify orders.',
      version: '1.0.0',
      inputs: [],
      secrets: [{ name: 'access_token', label: 'Access token', required: true }],
      tools: [
        {
          id: 'get_order',
          title: 'Get Order',
          description: 'Retrieve an order',
          http_method: 'GET',
          endpoint_url: 'https://api.example.com/orders',
          param_schema: [{ name: 'order_id', type: 'string', required: true }]
        }
      ]
    }
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  before do
    stub_request(:get, "https://api.github.com/repos/chatwoot/tools/commits?path=shopify&per_page=1")
      .to_return(status: 200, body: [{ sha: revision }].to_json, headers: { 'Content-Type' => 'application/json' })
    stub_request(:get, "https://raw.githubusercontent.com/chatwoot/tools/#{revision}/shopify/manifest.json")
      .to_return(status: 200, body: manifest.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  it 'previews, installs, lists, and uninstalls a toolset manifest', :aggregate_failures do
    post "/api/v1/accounts/#{account.id}/captain/tools_manifest/preview",
         params: { assistant_id: assistant.id, source: source }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response).to include(name: 'Shopify Tools', repository: 'chatwoot/tools', path: 'shopify',
                                     revision: revision, up_to_date: false)
    expect(json_response[:tools].first).to include(id: 'get_order', title: 'Get Order')
    expect(json_response[:fields].first).to include(name: 'access_token', section: 'secrets', type: 'password')

    expect do
      post "/api/v1/accounts/#{account.id}/captain/tools_manifest/install",
           params: {
             assistant_id: assistant.id,
             source: source,
             revision: revision,
             configuration: { inputs: {}, secrets: { access_token: 'secret' } }
           }, headers: admin.create_new_auth_token, as: :json
    end.to change(Captain::CustomTool, :count).by(1)

    expect(response).to have_http_status(:ok)
    installed_tool = assistant.custom_tools.last
    expect(installed_tool.source_metadata).to include(
      'repository' => 'chatwoot/tools', 'path' => 'shopify', 'version' => '1.0.0', 'revision' => revision
    )

    get "/api/v1/accounts/#{account.id}/captain/tools_manifest/installed",
        params: { assistant_id: assistant.id }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(json_response.first).to include(repository: 'chatwoot/tools', path: 'shopify', version: '1.0.0')

    expect do
      delete "/api/v1/accounts/#{account.id}/captain/tools_manifest/uninstall",
             params: { assistant_id: assistant.id, source: source }, headers: admin.create_new_auth_token, as: :json
    end.to change(Captain::CustomTool, :count).by(-1)
    expect(response).to have_http_status(:no_content)
  end

  it 'rejects invalid manifest sources' do
    post "/api/v1/accounts/#{account.id}/captain/tools_manifest/preview",
         params: { assistant_id: assistant.id, source: 'not-a-source' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_response[:error]).to be_present
  end
end
