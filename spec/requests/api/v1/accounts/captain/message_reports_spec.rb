require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::MessageReports', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:message) do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing)
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'creates a report for a message in the account' do
    expect do
      post "/api/v1/accounts/#{account.id}/captain/message_reports",
           params: { message_id: message.id, report_reason: 'incorrect_information', description: 'Wrong citation' },
           headers: agent.create_new_auth_token,
           as: :json
    end.to change(Captain::MessageReport, :count).by(1)

    expect(response).to have_http_status(:created)
    expect(json_response).to include(
      account_id: account.id, conversation_id: conversation.id, message_id: message.id,
      user_id: agent.id, report_reason: 'incorrect_information', description: 'Wrong citation'
    )
  end

  it 'rejects a message from another account' do
    other_message = create(:message)

    expect do
      post "/api/v1/accounts/#{account.id}/captain/message_reports",
           params: { message_id: other_message.id, report_reason: 'other' },
           headers: agent.create_new_auth_token,
           as: :json
    end.not_to change(Captain::MessageReport, :count)

    expect(response).to have_http_status(:not_found)
  end

  it 'returns 422 when the report reason is blank' do
    post "/api/v1/accounts/#{account.id}/captain/message_reports",
         params: { message_id: message.id, report_reason: '' },
         headers: agent.create_new_auth_token,
         as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
