require 'rails_helper'

RSpec.describe Copilot::AgentRunnerService, type: :service do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:thread) { create(:captain_copilot_thread, account: account, user: user, assistant: assistant) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:query_embedding) { Array.new(1536, 0.1) }

  before do
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: query_embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  def build_run(content: 'How do I reset it?', conversation_id: nil)
    user_message = thread.messages.create!(account: account, message_type: :user,
                                           message: { 'content' => content, 'status' => 'pending' })
    run = Copilot::Runs::Chat.create!(account: account, user: user, copilot_thread: thread, status: 'queued',
                                      context: { 'user_message_id' => user_message.id, 'conversation_id' => conversation_id }.compact)
    assistant_message = thread.messages.create!(account: account, message_type: :assistant,
                                                message: { 'content' => '', 'status' => 'processing', 'run_id' => run.id })
    run.update!(message: assistant_message)
    run
  end

  describe 'knowledge retrieval' do
    it 'references FAQ matches returned by faq_lookup with top_k 10' do
      faq = build(:captain_assistant_response, assistant: assistant, account: account,
                                               question: 'How do I reset my password?', answer: 'Use the link.')
      allow(Captain::AssistantResponse).to receive(:search).with(assistant, query_embedding, limit: 10).and_return([faq])
      fake_chat.on_ask = lambda do |chat, prompt|
        faq_tool = chat.tools.find { |tool| tool.name == 'faq_lookup' }
        chat.reply_content = "Answer using FAQ: #{faq_tool.execute(query: prompt)}"
      end
      run = build_run
      allow(Llm::FeatureRouter).to receive(:resolve).and_call_original

      described_class.new(run: run).perform

      expect(Llm::FeatureRouter).to have_received(:resolve).with(feature: 'copilot', account: account)
      expect(Captain::AssistantResponse).to have_received(:search).with(assistant, query_embedding, limit: 10)
      message = run.message.reload
      expect(message.message['content']).to include('Use the link.')
      expect(run.reload).to be_completed
      expect(run.transcript['content']).to include('Use the link.')
    end

    it 'injects available document titles and summaries into the prompt' do
      create(:captain_document, assistant: assistant, account: account, name: 'Password Guide',
                                content: 'Reset from settings.', status: :available, skip_processing: true)
      fake_chat.reply_content = 'See the password guide.'
      run = build_run

      described_class.new(run: run).perform

      expect(fake_chat.instructions).to include('Password Guide')
      expect(fake_chat.instructions).to include('Reset from settings.')
    end
  end

  describe 'conversation context' do
    it 'includes conversation message history in the LLM request' do
      inbox = create(:inbox, account: account)
      conversation = create(:conversation, account: account, inbox: inbox, status: :open)
      create(:message, conversation: conversation, inbox: inbox, account: account,
                       message_type: :incoming, content: 'Customer asks about billing')
      fake_chat.reply_content = 'Billing answer'
      run = build_run(conversation_id: conversation.id)

      described_class.new(run: run).perform

      contents = fake_chat.messages.map { |message| message[:content] }
      expect(contents).to include('Customer asks about billing')
      expect(fake_chat.instructions).to include(conversation.display_id.to_s)
      expect(run.reload).to be_completed
    end
  end

  describe 'web search' do
    it 'does not register or call web search without BRAVE_API_KEY' do
      fake_chat.on_ask = lambda do |chat, _prompt|
        chat.reply_content = "Tools: #{chat.tools.map(&:name).join(', ')}"
      end
      run = build_run

      with_modified_env(BRAVE_API_KEY: nil) do
        described_class.new(run: run).perform
      end

      expect(fake_chat.tools.map(&:name)).to eq(['faq_lookup'])
      expect(run.message.reload.message['content']).to eq('Tools: faq_lookup')
      expect(run.reload).to be_completed
    end

    it 'registers web_search and includes Stubbed Brave results in the LLM context' do
      stub_request(:get, 'https://api.search.brave.com/res/v1/web/search')
        .with(query: { 'q' => 'reset password' }, headers: { 'X-Subscription-Token' => 'brave-key' })
        .to_return(status: 200, body: { web: { results: [
          { title: 'Password Help', url: 'https://help.example.com/password', description: 'Reset instructions' }
        ] } }.to_json)
      tool_result = nil
      fake_chat.on_ask = lambda do |chat, _prompt|
        tool_result = chat.tools.find { |tool| tool.name == 'web_search' }.execute(query: 'reset password')
        chat.reply_content = tool_result
      end
      run = build_run

      with_modified_env(BRAVE_API_KEY: 'brave-key') do
        described_class.new(run: run).perform
      end

      expect(fake_chat.tools.map(&:name)).to include('web_search')
      expect(tool_result).to include('Password Help')
      expect(tool_result).to include('https://help.example.com/password')
      expect(tool_result).to include('Reset instructions')
      expect(run.message.reload.message['content']).to include('Password Help')
    end
  end

  describe 'suggested actions' do
    it 'turns a suggested action into an awaiting approval message when a conversation is attached' do
      conversation = create(:conversation, account: account, status: :open)
      fake_chat.reply_content = {
        content: 'Resolve this conversation.',
        suggested_action: { action: 'resolve_conversation', params: {} }
      }.to_json
      run = build_run(conversation_id: conversation.id)

      described_class.new(run: run).perform

      message = run.message.reload
      expect(run.reload).to be_awaiting_approval
      expect(message).to be_assistant_approval
      expect(message.message['run_id']).to eq(run.id)
      expect(message.message.dig('approval', 'status')).to eq('awaiting_approval')
      expect(message.message.dig('approval', 'action')).to eq('resolve_conversation')
      expect(message.message.dig('approval', 'targets').first['url']).to include("/conversations/#{conversation.id}")
    end

    it 'ignores a suggested action when no conversation is attached' do
      fake_chat.reply_content = { content: 'Plain answer', suggested_action: { action: 'resolve_conversation' } }.to_json
      run = build_run

      described_class.new(run: run).perform

      message = run.message.reload
      expect(run.reload).to be_completed
      expect(message).to be_assistant
      expect(message.message['content']).to eq('Plain answer')
    end
  end
end
