require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::AgentSessions', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:message) do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing)
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'returns the session for a generated message' do
    document = create(:captain_document, account: account, assistant: assistant, skip_processing: true,
                                         name: 'Password Guide', external_link: 'https://docs.example.com/password')
    faq = create(:captain_assistant_response, account: account, assistant: assistant, question: 'Reset password?')
    scenario = create(:captain_scenario, account: account, assistant: assistant, title: 'Billing')
    session = create(:captain_agent_session, account: account, assistant: assistant, subject: conversation,
                                             result: message, llm_model: 'gpt-6-luna',
                                             cited_document_ids: [document.id], document_ids: [document.id],
                                             faq_ids: [faq.id], used_faq_ids: [faq.id], scenario_ids: [scenario.id],
                                             run_context: [
                                              { 'role' => 'assistant', 'agent_name' => 'chatwoot_assistant',
                                                'tool_calls' => [{ 'name' => 'faq_lookup', 'arguments' => { 'query' => 'x' } }] },
                                              { 'role' => 'meta', 'final_action' => 'replied' }
                                            ])

    get "/api/v1/accounts/#{account.id}/captain/agent_sessions/#{message.id}",
        headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response).to include(id: session.id, llm_model: 'gpt-6-luna', final_action: 'replied')
    expect(json_response[:run_context].to_json).to include('faq_lookup')
    expect(json_response[:citations].first).to include(id: document.id, title: 'Password Guide',
                                                       link: 'https://docs.example.com/password')
    expect(json_response[:used_faqs].first[:id]).to eq(faq.id)
    expect(json_response[:scenarios].first).to include(id: scenario.id, title: 'Billing')
  end

  it 'returns not found for a message from another account' do
    other_message = create(:message)

    get "/api/v1/accounts/#{account.id}/captain/agent_sessions/#{other_message.id}",
        headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end
end
