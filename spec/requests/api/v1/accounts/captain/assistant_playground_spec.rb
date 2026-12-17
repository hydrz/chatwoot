require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Assistants playground', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:fake_chat) { FakeLlmChat.new }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  it 'runs a playground reply with trace and no conversation side effects', :aggregate_failures do
    fake_chat.on_ask = lambda do |chat, _prompt|
      handoff = chat.tools.find { |tool| tool.name == 'handoff' }
      result = handoff.execute(reason: 'Test handoff', reason_category: 'customer_request')
      chat.reply_content = "Playground answer: #{result}"
    end
    usage_before = account.reload.custom_attributes

    expect do
      post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/playground",
           params: {
             message_content: 'Hello',
             message_history: [{ role: 'user', content: 'Hello' }],
             request_id: 'req-1',
             playground_config: { scenario_ids: [], temporary_scenarios: [] }
           },
           headers: agent.create_new_auth_token, as: :json
    end.to change(Captain::AgentSession, :count).by(1)
                                                     .and not_change(Conversation, :count)
                                                     .and not_change(Message, :count)
                                                     .and not_change(ConversationOutcome, :count)

    expect(response).to have_http_status(:ok)
    expect(json_response[:request_id]).to eq('req-1')
    expect(json_response[:response]).to include('Playground handoff recorded')
    expect(json_response[:citations]).to eq([])
    expect(json_response[:duration_ms]).to be >= 0
    trace = json_response[:trace]
    expect(trace.find { |event| event[:type] == 'tool' && event[:name] == 'handoff' }).to include(
      arguments: include('reason' => 'Test handoff', 'reason_category' => 'customer_request'),
      status: 'completed',
      duration_ms: be >= 0,
      result_preview: include('Playground handoff recorded')
    )
    expect(trace.any? { |event| event[:type] == 'handoff' }).to be(true)
    expect(json_response.dig(:run_details, :events)).to eq(trace)

    session = Captain::AgentSession.last
    expect(session.source).to eq('playground')
    expect(session.assistant_id).to eq(assistant.id)
    expect(session.run_context.to_json).to include('handoff')
    expect(account.reload.custom_attributes).to eq(usage_before)
    expect(ActionCableBroadcastJob).to have_been_enqueued
  end

  it 'accepts the fallback message and conversation_history params' do
    fake_chat.reply_content = 'Fallback answer'

    post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/playground",
         params: { message: 'Hello', conversation_history: [] },
         headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:response]).to eq('Fallback answer')
    expect(json_response[:trace]).to eq([])
  end

  it 'returns an error structure when the LLM fails' do
    allow(Llm::Config).to receive(:with_api_key).and_raise(StandardError, 'LLM unavailable')

    post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/playground",
         params: { message_content: 'Hello', request_id: 'req-fail' },
         headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:error]).to include('LLM unavailable')
    expect(json_response[:request_id]).to eq('req-fail')
  end

  it 'requires a message' do
    post "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/playground",
         params: { message_content: '' },
         headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_response[:error]).to be_present
  end
end
