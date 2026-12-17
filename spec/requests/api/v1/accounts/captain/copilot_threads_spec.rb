require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::CopilotThreads', type: :request do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:headers) { user.create_new_auth_token }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/copilot_threads' do
    it 'lists only the current user threads newest first with pagination meta' do
      older = create(:captain_copilot_thread, account: account, user: user, assistant: assistant, title: 'Older')
      newer = create(:captain_copilot_thread, account: account, user: user, assistant: assistant, title: 'Newer')
      create(:captain_copilot_thread, account: account, user: create(:user, account: account), assistant: assistant)

      get "/api/v1/accounts/#{account.id}/captain/copilot_threads", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta]).to eq(total_count: 2, page: 1)
      expect(json_response[:payload].map { |thread| thread[:id] }).to eq([newer.id, older.id])
      expect(json_response[:payload].first[:assistant][:id]).to eq(assistant.id)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/copilot_threads' do
    it 'creates a thread with the selected assistant' do
      post "/api/v1/accounts/#{account.id}/captain/copilot_threads",
           params: { assistant_id: assistant.id }, headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:id]).to be_present
      expect(json_response[:assistant_id]).to eq(assistant.id)
      expect(CopilotThread.find(json_response[:id])).to have_attributes(account_id: account.id, user_id: user.id)
    end

    it 'creates the thread and first turn when a message is sent' do
      conversation = create(:conversation, account: account, status: :open)

      expect do
        post "/api/v1/accounts/#{account.id}/captain/copilot_threads",
             params: { assistant_id: assistant.id, conversation_id: conversation.id, message: 'How do I reset my password?' },
             headers: headers, as: :json
      end.to have_enqueued_job(Copilot::RunJob)

      expect(response).to have_http_status(:ok)
      thread = CopilotThread.find(json_response[:id])
      expect(thread.title).to include('How do I reset my password?')
      expect(thread.messages.order(:id).map(&:message_type)).to eq(%w[user assistant])
      run = thread.runs.sole
      expect(run.context['conversation_id']).to eq(conversation.id)
      expect(run.message.message['run_id']).to eq(run.id)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/copilot_threads/{id}/stop' do
    it 'marks active runs and their messages as stopped and keeps the job from running' do
      expect(Llm::Config).not_to receive(:with_api_key)
      thread = create(:captain_copilot_thread, account: account, user: user, assistant: assistant)
      user_message = thread.messages.create!(account: account, message_type: :user, message: { 'content' => 'Hi', 'status' => 'pending' })
      run = Copilot::Runs::Chat.create!(account: account, user: user, copilot_thread: thread, status: 'queued',
                                        context: { 'user_message_id' => user_message.id })
      assistant_message = thread.messages.create!(account: account, message_type: :assistant,
                                                  message: { 'content' => '', 'status' => 'processing', 'run_id' => run.id })
      run.update!(message: assistant_message)

      post "/api/v1/accounts/#{account.id}/captain/copilot_threads/#{thread.id}/stop", headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(run.reload).to be_stopped
      expect(user_message.reload.message['status']).to eq('stopped')
      expect(assistant_message.reload.message['status']).to eq('stopped')
      Copilot::RunJob.perform_now(run)
      expect(run.reload).to be_stopped
    end
  end
end
