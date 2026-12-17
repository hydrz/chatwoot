require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Scenarios', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:fake_chat) { FakeLlmChat.new }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'lists scenarios for an account member' do
    scenario = create(:captain_scenario, account: account, assistant: assistant, title: 'Billing', tools: ['handoff'])

    get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios",
        headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:meta]).to eq(total_count: 1, page: 1)
    expect(json_response[:payload].first).to include(
      id: scenario.id, title: 'Billing', instruction: scenario.instruction, tools: ['handoff'], enabled: true
    )
  end

  it 'creates, updates, and deletes scenarios for an administrator' do
    expect do
      post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios",
           params: { scenario: { title: 'Billing', description: 'Billing help', instruction: 'Handle billing', tools: ['faq_lookup'] } },
           headers: admin.create_new_auth_token, as: :json
    end.to change(Captain::Scenario, :count).by(1)

    expect(response).to have_http_status(:ok)
    scenario_id = json_response[:id]
    expect(json_response[:assistant_id]).to eq(assistant.id)

    patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios/#{scenario_id}",
          params: { scenario: { enabled: false } },
          headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(Captain::Scenario.find(scenario_id)).not_to be_enabled

    expect do
      delete "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios/#{scenario_id}",
             headers: admin.create_new_auth_token, as: :json
    end.to change(Captain::Scenario, :count).by(-1)
    expect(response).to have_http_status(:no_content)
  end

  it 'forbids agents from creating scenarios' do
    expect do
      post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios",
           params: { scenario: { title: 'Billing', instruction: 'Handle billing' } },
           headers: agent.create_new_auth_token, as: :json
    end.not_to change(Captain::Scenario, :count)
    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns tool suggestions from the catalog' do
    create(:captain_custom_tool, account: account, assistant: assistant, title: 'Get Order History',
                                 slug: 'custom_get_order_history')
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    fake_chat.reply_content = [{ tool_id: 'custom_get_order_history', phrase: 'order history' }].to_json

    post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios/tool_suggestions",
         params: { instruction: 'Check order history' },
         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:suggestions].first).to include(tool_id: 'custom_get_order_history',
                                                         tool_title: 'Get Order History')
  end

  it 'returns empty suggestions when the LLM fails' do
    create(:captain_custom_tool, account: account, assistant: assistant)
    allow(Llm::Config).to receive(:with_api_key).and_raise(StandardError, 'llm down')

    post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/scenarios/tool_suggestions",
         params: { instruction: 'Check order history' },
         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:suggestions]).to eq([])
  end
end
