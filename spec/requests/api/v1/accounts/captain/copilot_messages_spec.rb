require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::CopilotMessages', type: :request do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:thread) { create(:captain_copilot_thread, account: account, user: user, assistant: assistant, title: '') }
  let(:headers) { user.create_new_auth_token }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  def post_message(params)
    post "/api/v1/accounts/#{account.id}/captain/copilot_threads/#{thread.id}/copilot_messages",
         params: params, headers: headers, as: :json
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/copilot_threads/{thread.id}/copilot_messages' do
    it 'returns the thread messages and meta envelope' do
      first_message = thread.messages.create!(account: account, message_type: :user, message: { 'content' => 'First' })
      second_message = thread.messages.create!(account: account, message_type: :assistant, message: { 'content' => 'Second' })

      get "/api/v1/accounts/#{account.id}/captain/copilot_threads/#{thread.id}/copilot_messages",
          headers: headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta]).to eq(total_count: 2, page: 1)
      expect(json_response[:payload].map { |message| message[:id] }).to eq([first_message.id, second_message.id])
      expect(json_response[:payload].first[:copilot_thread][:id]).to eq(thread.id)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/copilot_threads/{thread.id}/copilot_messages' do
    it 'creates a user message, assistant placeholder, and queued run with conversation context' do
      conversation = create(:conversation, account: account, status: :open)

      expect do
        post_message(message: 'Please summarize this chat', conversation_id: conversation.id)
      end.to have_enqueued_job(Copilot::RunJob)

      expect(response).to have_http_status(:ok)
      expect(json_response[:message_type]).to eq('user')
      expect(thread.reload.title).to include('Please summarize this chat')
      assistant_message = thread.messages.order(:id).last
      expect(assistant_message).to be_assistant
      expect(assistant_message.message['content']).to eq('')
    end

    it 'stores the conversation context on the queued run' do
      conversation = create(:conversation, account: account, status: :open)

      post_message(message: 'Please summarize this chat', conversation_id: conversation.id)

      user_message, assistant_message = thread.messages.order(:id).last(2)
      run = thread.runs.last
      expect(run.status).to eq('queued')
      expect(run.context['conversation_id']).to eq(conversation.id)
      expect(run.context['user_message_id']).to eq(user_message.id)
      expect(run.message).to eq(assistant_message)
    end

    it 'returns the required message error for a blank message' do
      post_message(message: '   ')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_response[:error]).to eq(I18n.t('captain.copilot_message_required'))
    end

    it 'rejects messages after the account monthly Copilot limit is reached' do
      create(:installation_config, name: 'CAPTAIN_COPILOT_LIMITS', value: { account.id.to_s => 1 })

      post_message(message: 'First')
      expect(response).to have_http_status(:ok)

      post_message(message: 'Second')
      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_response[:error]).to eq(I18n.t('captain.copilot_limit'))
      expect(thread.reload.messages.where(message_type: :user).count).to eq(1)
    end

    it 'completes the assistant placeholder with the LLM answer and dispatches updated events' do
      query_embedding = Array.new(1536, 0.1)
      embedding_service = instance_double(Captain::Llm::EmbeddingService, call: query_embedding)
      allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
      faq = build(:captain_assistant_response, assistant: assistant, account: account,
                                               question: 'How do I reset it?', answer: 'Use the forgot password link.')
      allow(Captain::AssistantResponse).to receive(:search).with(assistant, query_embedding, limit: 10).and_return([faq])
      fake_chat = FakeLlmChat.new
      fake_chat.on_ask = lambda do |chat, prompt|
        result = chat.tools.find { |tool| tool.name == 'faq_lookup' }.execute(query: prompt)
        chat.reply_content = "FAQ answer: #{result}"
      end
      allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
      allow(Rails.configuration.dispatcher).to receive(:dispatch).and_call_original

      post_message(message: 'How do I reset it?')
      run = thread.reload.runs.last
      placeholder = run.message
      expect(placeholder.message['content']).to eq('')

      perform_enqueued_jobs(only: Copilot::RunJob)

      expect(placeholder.reload.message['content']).to include('Use the forgot password link.')
      expect(run.reload).to be_completed
      expect(run.transcript['content']).to include('Use the forgot password link.')
      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::COPILOT_MESSAGE_UPDATED, kind_of(Time), hash_including(message: kind_of(CopilotMessage)))
    end
  end
end
