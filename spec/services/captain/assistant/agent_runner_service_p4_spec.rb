require 'rails_helper'
require 'resolv'

RSpec.describe Captain::Assistant::AgentRunnerService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) do
    create(:captain_assistant, account: account, config: { 'product_name' => 'Acme', 'instructions' => 'Use our FAQ.' })
  end
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:query_embedding) { Array.new(1536, 0.1) }
  let(:history) { [{ role: 'user', content: 'Please help me' }] }

  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: query_embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  def runner
    described_class.new(assistant: assistant, conversation: conversation)
  end

  describe 'scenario delegation' do
    it 'registers enabled scenarios and runs the scenario instruction with the scenario tool subset' do
      scenario = create(:captain_scenario, account: account, assistant: assistant, title: 'Billing',
                                           description: 'Handles billing questions',
                                           instruction: 'Use the scenario instructions now.',
                                           tools: ['custom_order_lookup'])
      create(:captain_custom_tool, account: account, assistant: assistant, title: 'Order Lookup',
                                   slug: 'custom_order_lookup')
      create(:captain_custom_tool, account: account, assistant: assistant, title: 'Internal Tool',
                                   slug: 'custom_internal')
      child_tools = nil
      parent_instructions = nil
      fake_chat.on_ask = lambda do |chat, _prompt|
        if chat.instructions.include?('Use the scenario instructions now.')
          child_tools = chat.tools.map(&:name)
          chat.reply_content = 'Scenario resolved your order.'
        else
          parent_instructions = chat.instructions
          scenario_tool = chat.tools.find { |tool| tool.name == scenario.handoff_tool_name }
          scenario_tool.execute
          chat.reply_content = 'Parent reply'
        end
      end

      result = runner.generate_response(message_history: history)

      expect(result).to eq('Scenario resolved your order.')
      expect(parent_instructions).to include('Handles billing questions')
      expect(child_tools).to contain_exactly('faq_lookup', 'handoff', 'custom_order_lookup')
      expect(fake_chat.instructions).to include('Use the scenario instructions now.')
    end

    it 'does not register a delegation tool for disabled scenarios' do
      create(:captain_scenario, account: account, assistant: assistant, enabled: false)
      fake_chat.on_ask = lambda do |chat, _prompt|
        chat.reply_content = 'Plain answer'
      end

      result = runner.generate_response(message_history: history)

      expect(result).to eq('Plain answer')
      expect(fake_chat.tools.map(&:name)).to contain_exactly('faq_lookup', 'handoff')
    end
  end

  describe 'custom tools' do
    it 'registers enabled custom tools and feeds their result back to the model' do
      create(:captain_custom_tool, account: account, assistant: assistant, title: 'Order Lookup',
                                   slug: 'custom_order_lookup', endpoint_url: 'https://api.example.com/orders',
                                   http_method: 'GET', auth_type: 'bearer',
                                   auth_config: { 'token' => 'secret-token' },
                                   param_schema: [{ 'name' => 'order_id', 'type' => 'string', 'required' => true }])
      stub = stub_request(:get, 'https://api.example.com/orders')
             .with(query: { 'order_id' => 'A-1' }, headers: { 'Authorization' => 'Bearer secret-token' })
             .to_return(status: 200, body: '{"status":"shipped"}')
      fake_chat.on_ask = lambda do |chat, _prompt|
        custom_tool = chat.tools.find { |tool| tool.name == 'custom_order_lookup' }
        tool_result = custom_tool.execute(order_id: 'A-1')
        chat.reply_content = "Order status: #{tool_result}"
      end

      result = runner.generate_response(message_history: history)

      expect(result).to include('shipped')
      expect(stub).to have_been_requested
    end
  end

  describe 'citations' do
    let(:document) do
      create(:captain_document, assistant: assistant, account: account, name: 'Password Guide',
                                external_link: 'https://docs.example.com/password', skip_processing: true)
    end

    before do
      assistant.update!(config: assistant.config.merge('feature_citation' => true))
      faq = create(:captain_assistant_response, assistant: assistant, account: account, documentable: document,
                                                question: 'How do I reset my password?', answer: 'Use the link.')
      allow(Captain::AssistantResponse).to receive(:search).and_return([faq])
      fake_chat.on_ask = lambda do |chat, _prompt|
        faq_tool = chat.tools.find { |tool| tool.name == 'faq_lookup' }
        faq_tool.execute(query: 'reset password')
        chat.reply_content = 'Use the reset password link.'
      end
    end

    it 'appends deduplicated source lines when feature_citation is enabled' do
      result = runner.generate_response(message_history: history)

      expect(result).to include('Use the reset password link.')
      expect(result).to include('来源：Password Guide https://docs.example.com/password')
    end

    it 'does not append citations for PDF documents' do
      document.update!(external_link: 'PDF: manual.pdf')

      result = runner.generate_response(message_history: history)

      expect(result).not_to include('来源：')
    end

    it 'does not append citations for private-network URLs' do
      document.update!(external_link: 'http://10.0.0.5/help')

      result = runner.generate_response(message_history: history)

      expect(result).not_to include('来源：')
    end

    it 'keeps the phase 1 behavior when feature_citation is disabled' do
      assistant.update!(config: assistant.config.merge('feature_citation' => false))

      result = runner.generate_response(message_history: history)

      expect(result).to eq('Use the reset password link.')
    end
  end

  describe 'response post-processing' do
    it 'retries once when the reply leaks a tool call marker' do
      ask_count = 0
      fake_chat.on_ask = lambda do |chat, _prompt|
        ask_count += 1
        chat.reply_content = if ask_count == 1
                               '<tool_call>{"name":"faq_lookup"}</tool_call>'
                             else
                               'Clean answer'
                             end
      end

      result = runner.generate_response(message_history: history)

      expect(result).to eq('Clean answer')
      expect(ask_count).to eq(2)
    end

    it 'hands off with error action when the retry still leaks a tool call marker' do
      fake_chat.on_ask = lambda do |chat, _prompt|
        chat.reply_content = '<tool_call>{"name":"faq_lookup"}</tool_call>'
      end

      result = runner.generate_response(message_history: history)

      expect(result).to eq('')
      expect(conversation.reload).to be_open
      expect(conversation.messages.where(private: true).last.content).to include('AI handoff')
    end

    it 'rewrites an overlong reply with the LLM' do
      fake_chat.on_ask = lambda do |chat, _prompt|
        chat.reply_content = if chat.instructions.include?('Rewrite the customer support reply')
                               'Short answer'
                             else
                               'a' * 12_000
                             end
      end

      result = runner.generate_response(message_history: history)

      expect(result).to eq('Short answer')
    end

    it 'truncates and errors when the rewritten reply is still overlong' do
      fake_chat.reply_content = 'b' * 12_000

      result = runner.generate_response(message_history: history)

      expect(result.length).to eq(described_class::MAX_RESPONSE_LENGTH)
      expect(conversation.reload).to be_open
    end
  end

  describe 'agent sessions' do
    it 'records a session with the tool call sequence and FAQ ids' do
      faq = create(:captain_assistant_response, assistant: assistant, account: account,
                                                question: 'How do I reset it?', answer: 'Use the link.')
      allow(Captain::AssistantResponse).to receive(:search).and_return([faq])
      fake_chat.on_ask = lambda do |chat, _prompt|
        faq_tool = chat.tools.find { |tool| tool.name == 'faq_lookup' }
        faq_tool.execute(query: 'reset it')
        chat.reply_content = 'Use the link.'
      end

      runner.generate_response(message_history: history)

      session = Captain::AgentSession.last
      expect(session).to have_attributes(account_id: account.id, assistant_id: assistant.id, subject: conversation)
      expect(session.run_context.to_json).to include('faq_lookup')
      expect(session.faq_ids).to include(faq.id)
      expect(session.final_action).to eq('replied')
    end
  end
end
