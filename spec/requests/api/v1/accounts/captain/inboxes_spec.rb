require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Inboxes', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:second_inbox) { create(:inbox, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/assistants/{assistant_id}/inboxes' do
    it 'returns the inboxes bound to the assistant' do
      create(:captain_inbox, captain_assistant: assistant, inbox: inbox)

      get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:payload].first).to include(id: inbox.id, name: inbox.name, channel_type: inbox.channel_type)
      expect(json_response[:meta]).to eq(total_count: 1, page: 1)
    end

    it 'returns unauthorized for unauthenticated requests' do
      get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes", as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns not found for an assistant from another account' do
      other_assistant = create(:captain_assistant)

      get "/api/v1/accounts/#{account.id}/captain/assistants/#{other_assistant.id}/inboxes",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/assistants/{assistant_id}/inboxes' do
    let(:valid_params) { { inbox: { inbox_id: second_inbox.id } } }

    it 'binds the inbox for an administrator' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes",
             params: valid_params,
             headers: admin.create_new_auth_token,
             as: :json
      end.to change(CaptainInbox, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_response[:id]).to eq(second_inbox.id)
    end

    it 'forbids agents from binding inboxes' do
      post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes",
           params: valid_params,
           headers: agent.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns not found for an inbox from another account' do
      other_inbox = create(:inbox)

      post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes",
           params: { inbox: { inbox_id: other_inbox.id } },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/captain/assistants/{assistant_id}/inboxes/{inbox_id}' do
    before { create(:captain_inbox, captain_assistant: assistant, inbox: inbox) }

    it 'unbinds the inbox for an administrator' do
      expect do
        delete "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes/#{inbox.id}",
               headers: admin.create_new_auth_token,
               as: :json
      end.to change(CaptainInbox, :count).by(-1)

      expect(response).to have_http_status(:no_content)
    end

    it 'returns not found when the binding does not exist' do
      delete "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/inboxes/0",
             headers: admin.create_new_auth_token,
             as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
