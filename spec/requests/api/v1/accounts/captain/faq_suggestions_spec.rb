require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::FaqSuggestions', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/faq_suggestions' do
    let!(:high) do
      create(:captain_faq_suggestion, assistant: assistant, account: account, source_count: 3,
                                      question: 'How do I reset my password?', answer: 'Use the reset link.')
    end
    let!(:mid) do
      create(:captain_faq_suggestion, assistant: assistant, account: account, source_count: 2,
                                      question: 'Reset password help', answer: 'Password reset via email.')
    end
    let!(:low) do
      create(:captain_faq_suggestion, assistant: assistant, account: account, source_count: 1,
                                      question: 'How do I pay?', answer: 'Open the billing page.')
    end
    let!(:dismissed) do
      create(:captain_faq_suggestion, assistant: assistant, account: account, status: :dismissed,
                                      source_count: 10, question: 'Dismissed password question?')
    end
    let(:other_assistant_suggestion) do
      other_assistant = create(:captain_assistant, account: account)
      create(:captain_faq_suggestion, assistant: other_assistant, account: account, source_count: 5)
    end

    before { other_assistant_suggestion }

    it 'returns open suggestions ordered by source_count for an account member' do
      get "/api/v1/accounts/#{account.id}/captain/faq_suggestions",
          params: { assistant_id: assistant.id }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta]).to eq(total_count: 3, page: 1)
      expect(json_response[:payload].map { |item| item[:id] }).to eq([high.id, mid.id, low.id])
      expect(json_response[:payload].first).to include(
        id: high.id, question: high.question, answer: high.answer, language: 'en',
        source_count: 3, status: 'open', assistant_id: assistant.id,
        created_at: high.created_at.to_i, updated_at: high.updated_at.to_i
      )
      expect(json_response[:payload].first.dig(:assistant, :id)).to eq(assistant.id)
    end

    it 'filters by status, assistant, and search term' do
      get "/api/v1/accounts/#{account.id}/captain/faq_suggestions",
          params: { status: 'dismissed' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |item| item[:id] }).to eq([dismissed.id])

      get "/api/v1/accounts/#{account.id}/captain/faq_suggestions",
          params: { assistant_id: assistant.id, search: 'password' },
          headers: agent.create_new_auth_token, as: :json
      expect(json_response[:meta][:total_count]).to eq(2)
      expect(json_response[:payload].map { |item| item[:id] }).to eq([high.id, mid.id])
    end

    it 'returns unauthorized for unauthenticated requests' do
      get "/api/v1/accounts/#{account.id}/captain/faq_suggestions", as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/faq_suggestions/{id}' do
    let!(:suggestion) { create(:captain_faq_suggestion, assistant: assistant, account: account) }

    it 'returns the suggestion with its source observations' do
      conversation = create(:conversation, account: account)
      observation = create(:captain_faq_observation, conversation: conversation, account: account,
                                                     faq_suggestion: suggestion,
                                                     generated_question: 'Original question?')

      get "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:id]).to eq(suggestion.id)
      expect(json_response[:observations].first).to include(
        id: observation.id, generated_question: 'Original question?', status: 'attached'
      )
      expect(json_response[:observations].first.dig(:conversation, :display_id)).to eq(conversation.display_id)
    end

    it 'returns not found for a suggestion from another account' do
      other_suggestion = create(:captain_faq_suggestion)

      get "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{other_suggestion.id}",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/captain/faq_suggestions/{id}' do
    let!(:suggestion) { create(:captain_faq_suggestion, assistant: assistant, account: account) }

    it 'updates an open suggestion' do
      patch "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}",
            params: { faq_suggestion: { question: 'Edited question?', answer: 'Edited answer.' } },
            headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:question]).to eq('Edited question?')
      expect(json_response[:answer]).to eq('Edited answer.')
      expect(suggestion.reload).to have_attributes(question: 'Edited question?', answer: 'Edited answer.')
    end

    it 'returns 422 when updating a processed suggestion' do
      suggestion.update!(status: :dismissed)

      patch "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}",
            params: { faq_suggestion: { question: 'Edited question?' } },
            headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(suggestion.reload.question).not_to eq('Edited question?')
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/faq_suggestions/{id}/approve' do
    let!(:suggestion) do
      create(:captain_faq_suggestion, assistant: assistant, account: account,
                                      question: 'Original question?', answer: 'Original answer.')
    end

    it 'approves with edits into an approved FAQ and triggers embedding' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}/approve",
             params: { faq_suggestion: { question: 'Edited question?', answer: 'Edited answer.' } },
             headers: agent.create_new_auth_token, as: :json
      end.to change(Captain::AssistantResponse, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_response[:status]).to eq('approved')
      expect(json_response[:question]).to eq('Edited question?')

      faq = Captain::AssistantResponse.last
      expect(faq).to have_attributes(
        assistant: assistant, account: account, question: 'Edited question?',
        answer: 'Edited answer.', status: 'approved'
      )
      expect(suggestion.reload).to have_attributes(
        status: 'approved', question: 'Edited question?', answer: 'Edited answer.'
      )
      expect(Captain::Llm::UpdateEmbeddingJob).to have_been_enqueued.with(faq)
    end

    it 'returns 422 when approving an already processed suggestion' do
      suggestion.update!(status: :approved)

      expect do
        post "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}/approve",
             headers: agent.create_new_auth_token, as: :json
      end.not_to change(Captain::AssistantResponse, :count)

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/faq_suggestions/{id}/dismiss' do
    let!(:suggestion) { create(:captain_faq_suggestion, assistant: assistant, account: account) }

    it 'dismisses an open suggestion' do
      post "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}/dismiss",
           headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:status]).to eq('dismissed')
      expect(suggestion.reload).to be_dismissed
    end

    it 'returns 422 when dismissing a processed suggestion' do
      suggestion.update!(status: :approved)

      post "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}/dismiss",
           headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(suggestion.reload).to be_approved
    end
  end
end
