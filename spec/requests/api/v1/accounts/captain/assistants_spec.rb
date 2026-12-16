require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Assistants', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/assistants' do
    it 'returns unauthorized for unauthenticated requests' do
      get "/api/v1/accounts/#{account.id}/captain/assistants", as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns assistants with response counts and inbox ids' do
      assistant = create(:captain_assistant, account: account)
      inbox = create(:inbox, account: account)
      create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
      create_list(:captain_assistant_response, 2, assistant: assistant)
      empty_assistant = create(:captain_assistant, account: account)

      get "/api/v1/accounts/#{account.id}/captain/assistants",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta]).to eq(total_count: 2, page: 1)

      payload = json_response[:payload].index_by { |item| item[:id] }
      expect(payload[assistant.id]).to include(
        id: assistant.id,
        account_id: account.id,
        name: assistant.name,
        description: assistant.description,
        config: assistant.config,
        avatar_url: '',
        approved_responses_count: 2,
        inbox_ids: [inbox.id]
      )
      expect(payload[empty_assistant.id]).to include(approved_responses_count: 0, inbox_ids: [])
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/assistants/{id}' do
    let(:assistant) { create(:captain_assistant, account: account) }

    it 'returns the assistant for an account member' do
      get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:id]).to eq(assistant.id)
      expect(json_response).to include(:name, :description, :config, :response_guidelines, :guardrails, :created_at, :updated_at)
    end

    it 'returns not found for an assistant from another account' do
      other_assistant = create(:captain_assistant)

      get "/api/v1/accounts/#{account.id}/captain/assistants/#{other_assistant.id}",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/assistants' do
    let(:valid_attributes) do
      {
        assistant: {
          name: 'New Assistant',
          description: 'Assistant Description',
          response_guidelines: ['Be concise'],
          guardrails: ['Stay on topic'],
          config: {
            product_name: 'Chatwoot',
            feature_faq: true,
            feature_memory: false,
            feature_citation: true
          }
        }
      }
    end

    it 'forbids agents from creating assistants' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/assistants",
             params: valid_attributes,
             headers: agent.create_new_auth_token,
             as: :json
      end.not_to change(Captain::Assistant, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'creates an assistant for an administrator' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/assistants",
             params: valid_attributes,
             headers: admin.create_new_auth_token,
             as: :json
      end.to change(Captain::Assistant, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_response[:name]).to eq('New Assistant')
      expect(json_response[:response_guidelines]).to eq(['Be concise'])
      expect(json_response[:guardrails]).to eq(['Stay on topic'])
      expect(json_response[:config]).to include(product_name: 'Chatwoot', feature_faq: true, feature_citation: true)
    end

    it 'returns unprocessable entity for invalid params' do
      post "/api/v1/accounts/#{account.id}/captain/assistants",
           params: { assistant: { name: '', description: '' } },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/captain/assistants/{id}' do
    let(:assistant) do
      create(:captain_assistant, account: account, config: { 'product_name' => 'Chatwoot', 'feature_citation' => true })
    end

    it 'updates the assistant and merges config for an administrator' do
      patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
            params: {
              assistant: {
                name: 'Updated Assistant',
                response_guidelines: ['Updated guideline'],
                config: { feature_citation: false }
              }
            },
            headers: admin.create_new_auth_token,
            as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:name]).to eq('Updated Assistant')
      expect(json_response[:response_guidelines]).to eq(['Updated guideline'])
      expect(json_response[:config]).to include(product_name: 'Chatwoot', feature_citation: false)
      expect(assistant.reload.config).to include('product_name' => 'Chatwoot', 'feature_citation' => false)
    end

    it 'forbids agents from updating assistants' do
      patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
            params: { assistant: { name: 'Updated Assistant' } },
            headers: agent.create_new_auth_token,
            as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/captain/assistants/{id}' do
    let!(:assistant) { create(:captain_assistant, account: account) }

    it 'deletes the assistant for an administrator' do
      expect do
        delete "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
               headers: admin.create_new_auth_token,
               as: :json
      end.to change(Captain::Assistant, :count).by(-1)

      expect(response).to have_http_status(:no_content)
    end

    it 'forbids agents from deleting assistants' do
      delete "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
             headers: agent.create_new_auth_token,
             as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
