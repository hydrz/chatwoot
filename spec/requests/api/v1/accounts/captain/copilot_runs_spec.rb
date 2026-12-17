require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::CopilotRuns', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:headers) { admin.create_new_auth_token }

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  def create_approval_run(conversation)
    thread = create(:captain_copilot_thread, account: account, user: admin, assistant: assistant)
    user_message = thread.messages.create!(account: account, message_type: :user, message: { 'content' => 'Resolve it', 'status' => 'pending' })
    run = Copilot::Runs::Chat.create!(account: account, user: admin, copilot_thread: thread, status: 'queued',
                                      context: { 'conversation_id' => conversation.id, 'user_message_id' => user_message.id })
    assistant_message = thread.messages.create!(account: account, message_type: :assistant,
                                                message: { 'content' => '', 'status' => 'processing', 'run_id' => run.id })
    run.update!(message: assistant_message)
    fake_chat.reply_content = {
      content: 'This conversation can be resolved.',
      suggested_action: { action: 'resolve_conversation', params: {} }
    }.to_json
    Copilot::RunJob.perform_now(run)
    run.reload
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/copilot_runs/{run.id}/approve' do
    it 'executes the action and marks the run and message approved' do
      conversation = create(:conversation, account: account, status: :open)
      run = create_approval_run(conversation)
      expect(run).to be_awaiting_approval

      post "/api/v1/accounts/#{account.id}/captain/copilot_runs/#{run.id}/approve", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to be_resolved
      expect(run.reload).to be_approved
      expect(json_response[:message][:approval][:status]).to eq('approved')
      expect(json_response[:message_type]).to eq('assistant_approval')
    end

    it 'returns 422 on a repeat approve' do
      conversation = create(:conversation, account: account, status: :open)
      run = create_approval_run(conversation)

      post "/api/v1/accounts/#{account.id}/captain/copilot_runs/#{run.id}/approve", headers: headers, as: :json
      expect(response).to have_http_status(:ok)

      post "/api/v1/accounts/#{account.id}/captain/copilot_runs/#{run.id}/approve", headers: headers, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_response[:error]).to eq(I18n.t('captain.copilot.approval_already_decided'))
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/copilot_runs/{run.id}/reject' do
    it 'marks the run and message rejected without changing the conversation' do
      conversation = create(:conversation, account: account, status: :open)
      run = create_approval_run(conversation)

      post "/api/v1/accounts/#{account.id}/captain/copilot_runs/#{run.id}/reject", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to be_open
      expect(run.reload).to be_rejected
      expect(json_response[:message][:approval][:status]).to eq('rejected')
    end
  end
end
