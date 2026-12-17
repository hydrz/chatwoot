require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Assistants help center portals', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:portal) { create(:portal, account: account) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'accepts help_center_portal_ids in the assistant config' do
    patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
          params: { assistant: { config: { help_center_portal_ids: [portal.id] } } },
          headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:config][:help_center_portal_ids]).to eq([portal.id])
    expect(assistant.reload.help_center_portal_ids).to eq([portal.id])
  end

  it 'rejects a portal that belongs to another account' do
    foreign_portal = create(:portal)

    patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
          params: { assistant: { config: { help_center_portal_ids: [foreign_portal.id] } } },
          headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
