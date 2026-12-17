require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Assistants phase 4 settings', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'updates runtime settings including the audience tree' do
    audience = {
      combinator: 'all',
      conditions: [
        { source: 'contact', attribute_key: 'city', operator: 'equal_to', values: ['上海'] }
      ]
    }

    patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
          params: {
            assistant: {
              config: {
                welcome_message: 'Welcome!',
                response_window: 'business_hours',
                auto_resolve_mode: 'evaluated',
                auto_resolve_after: 75,
                send_inactivity_resolution_message: false,
                feature_contact_attributes: true,
                audience: audience
              }
            }
          },
          headers: admin.create_new_auth_token,
          as: :json

    expect(response).to have_http_status(:ok)
    assistant.reload
    expect(assistant.welcome_message).to eq('Welcome!')
    expect(assistant.response_window).to eq('business_hours')
    expect(assistant.auto_resolve_after).to eq(75)
    expect(assistant.send_inactivity_resolution_message).to be(false)
    expect(assistant.feature_contact_attributes).to be(true)
    expect(assistant.audience.dig('conditions', 0, 'attribute_key')).to eq('city')
  end

  it 'returns 422 for an invalid audience tree' do
    patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
          params: { assistant: { config: { audience: { combinator: 'all', conditions: 'invalid' } } } },
          headers: admin.create_new_auth_token,
          as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'returns 422 for an invalid auto_resolve_after' do
    patch "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}",
          params: { assistant: { config: { auto_resolve_after: 7 } } },
          headers: admin.create_new_auth_token,
          as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'lists built-in and custom tools for the assistant' do
    create(:captain_custom_tool, account: account, assistant: assistant, title: 'Order Lookup',
                                 slug: 'custom_order_lookup')

    get "/api/v1/accounts/#{account.id}/captain/assistants/tools",
        params: { assistant_id: assistant.id }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    ids = json_response.map { |tool| tool[:id] }
    expect(ids).to include('faq_lookup', 'handoff', 'custom_order_lookup')
  end
end
