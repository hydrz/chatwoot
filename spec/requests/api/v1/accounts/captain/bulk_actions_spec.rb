require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::BulkActions', type: :request do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:headers) { user.create_new_auth_token }

  before do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/bulk_actions' do
    it 'enqueues one assistant response build per conversation and returns the accepted count' do
      first_conversation = create(:conversation, account: account, inbox: inbox, status: :pending)
      second_conversation = create(:conversation, account: account, inbox: inbox, status: :pending)

      expect do
        post "/api/v1/accounts/#{account.id}/captain/bulk_actions",
             params: { conversation_ids: [first_conversation.id, second_conversation.id], action: 'respond' },
             headers: headers, as: :json
      end.to have_enqueued_job(Captain::Conversation::ResponseBuilderJob).exactly(2).times

      expect(response).to have_http_status(:ok)
      expect(json_response[:count]).to eq(2)
      expect(Captain::Conversation::ResponseBuilderJob)
        .to have_been_enqueued.with(first_conversation, assistant)
      expect(Captain::Conversation::ResponseBuilderJob)
        .to have_been_enqueued.with(second_conversation, assistant)
    end

    it 'returns 422 for an unknown action' do
      post "/api/v1/accounts/#{account.id}/captain/bulk_actions",
           params: { conversation_ids: [], action: 'delete' }, headers: headers, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
