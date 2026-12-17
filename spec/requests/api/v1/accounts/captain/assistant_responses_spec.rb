require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::AssistantResponses', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:other_assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/assistant_responses' do
    let!(:matching) do
      create(:captain_assistant_response, assistant: assistant, account: account,
                                          question: 'How to reset password?', answer: 'Use forgot password')
    end

    before do
      create(:captain_assistant_response, assistant: other_assistant, account: account,
                                          question: 'How to change email?', answer: 'Go to settings')
    end

    it 'returns paginated responses for an account member' do
      get "/api/v1/accounts/#{account.id}/captain/assistant_responses",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta]).to eq(total_count: 2, page: 1)
      expect(json_response[:payload].first).to include(:id, :question, :answer, :status, :assistant, :created_at, :updated_at)
    end

    it 'filters by assistant, status, and search term' do
      get "/api/v1/accounts/#{account.id}/captain/assistant_responses",
          params: { assistant_id: assistant.id, status: 'approved', search: 'password' },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta][:total_count]).to eq(1)
      expect(json_response[:payload].first[:id]).to eq(matching.id)
      expect(json_response[:payload].first.dig(:assistant, :id)).to eq(assistant.id)
    end

    it 'returns no results for an unknown status filter' do
      get "/api/v1/accounts/#{account.id}/captain/assistant_responses",
          params: { status: 'pending' },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:payload]).to be_empty
    end

    it 'filters responses by document_id' do
      document = create(:captain_document, assistant: assistant, account: account, skip_processing: true)
      document_response = create(:captain_assistant_response, assistant: assistant, account: account,
                                                              documentable: document, question: 'From document?')

      get "/api/v1/accounts/#{account.id}/captain/assistant_responses",
          params: { document_id: document.id },
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta][:total_count]).to eq(1)
      expect(json_response[:payload].first[:id]).to eq(document_response.id)
      expect(json_response[:payload].first.dig(:documentable, :type)).to eq('Captain::Document')
    end

    it 'returns unauthorized for unauthenticated requests' do
      get "/api/v1/accounts/#{account.id}/captain/assistant_responses", as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/assistant_responses/{id}' do
    let!(:response_record) { create(:captain_assistant_response, assistant: assistant, account: account) }

    it 'returns the response' do
      get "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{response_record.id}",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:id]).to eq(response_record.id)
      expect(json_response[:question]).to eq(response_record.question)
      expect(json_response[:answer]).to eq(response_record.answer)
    end

    it 'returns not found for a response from another account' do
      other_response = create(:captain_assistant_response)

      get "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{other_response.id}",
          headers: agent.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/assistant_responses' do
    let(:valid_params) do
      {
        assistant_response: {
          question: 'Test question?',
          answer: 'Test answer',
          assistant_id: assistant.id
        }
      }
    end

    it 'creates an approved response as the current user for an administrator' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/assistant_responses",
             params: valid_params,
             headers: admin.create_new_auth_token,
             as: :json
      end.to change(Captain::AssistantResponse, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(Captain::Llm::UpdateEmbeddingJob).to have_been_enqueued
      expect(json_response[:question]).to eq('Test question?')
      expect(json_response[:answer]).to eq('Test answer')
      expect(json_response[:status]).to eq('approved')
      expect(json_response[:documentable]).to include(type: 'User', id: admin.id)
    end

    it 'forbids agents from creating responses' do
      post "/api/v1/accounts/#{account.id}/captain/assistant_responses",
           params: valid_params,
           headers: agent.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not create a response for an assistant from another account' do
      foreign_assistant = create(:captain_assistant)
      params = valid_params.deep_merge(assistant_response: { assistant_id: foreign_assistant.id })

      expect do
        post "/api/v1/accounts/#{account.id}/captain/assistant_responses",
             params: params,
             headers: admin.create_new_auth_token,
             as: :json
      end.not_to change(Captain::AssistantResponse, :count)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'returns unprocessable entity for invalid params' do
      post "/api/v1/accounts/#{account.id}/captain/assistant_responses",
           params: { assistant_response: { question: '', answer: '', assistant_id: assistant.id } },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/captain/assistant_responses/{id}' do
    let!(:response_record) { create(:captain_assistant_response, assistant: assistant, account: account) }

    it 'updates the response for an administrator' do
      patch "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{response_record.id}",
            params: { assistant_response: { question: 'Updated question?', answer: 'Updated answer' } },
            headers: admin.create_new_auth_token,
            as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:question]).to eq('Updated question?')
      expect(json_response[:answer]).to eq('Updated answer')
    end

    it 'forbids agents from updating responses' do
      patch "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{response_record.id}",
            params: { assistant_response: { question: 'Updated question?' } },
            headers: agent.create_new_auth_token,
            as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not move a response to an assistant from another account' do
      foreign_assistant = create(:captain_assistant)

      patch "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{response_record.id}",
            params: { assistant_response: { assistant_id: foreign_assistant.id } },
            headers: admin.create_new_auth_token,
            as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response_record.reload.assistant).to eq(assistant)
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/captain/assistant_responses/{id}' do
    let!(:response_record) { create(:captain_assistant_response, assistant: assistant, account: account) }

    it 'deletes the response for an administrator' do
      expect do
        delete "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{response_record.id}",
               headers: admin.create_new_auth_token,
               as: :json
      end.to change(Captain::AssistantResponse, :count).by(-1)

      expect(response).to have_http_status(:no_content)
    end

    it 'forbids agents from deleting responses' do
      delete "/api/v1/accounts/#{account.id}/captain/assistant_responses/#{response_record.id}",
             headers: agent.create_new_auth_token,
             as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
