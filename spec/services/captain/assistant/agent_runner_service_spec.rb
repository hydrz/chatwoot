require 'rails_helper'

RSpec.describe Captain::Assistant::AgentRunnerService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) do
    create(:captain_assistant, account: account, config: { 'product_name' => 'Acme', 'instructions' => 'Use our FAQ.' })
  end
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:query_embedding) { Array.new(1536, 0.1) }
  let(:faq) do
    create(:captain_assistant_response,
           assistant: assistant,
           account: account,
           question: 'How do I reset my password?',
           answer: 'Use the Forgot Password link on the login page.',
           embedding: query_embedding)
  end
  let(:fake_chat) { FakeLlmChat.new }

  before do
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: query_embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  it 'retrieves a matching FAQ through the faq_lookup tool and answers from it' do
    faq
    tool_result = nil
    fake_chat.on_ask = lambda do |chat, _prompt|
      faq_tool = chat.tools.find { |tool| tool.name == 'faq_lookup' }
      tool_result = faq_tool.execute(query: 'I forgot my password, how can I change it?')
      chat.reply_content = 'Use the Forgot Password link on the login page.'
    end

    result = described_class.new(assistant: assistant, conversation: conversation)
                            .generate_response(message_history: [{ role: 'user', content: 'I forgot my password' }])

    expect(result).to eq('Use the Forgot Password link on the login page.')
    expect(tool_result).to include('How do I reset my password?')
    expect(tool_result).to include('Use the Forgot Password link on the login page.')
    expect(fake_chat.tools.map(&:name)).to contain_exactly('faq_lookup', 'handoff')
    expect(fake_chat.instructions).to include('Only answer using information returned by faq_lookup')
    expect(fake_chat.instructions).to include('call the handoff tool')
    expect(fake_chat.temperature).to eq(assistant.temperature)
  end

  it 'falls back to the conversation history when no history is provided' do
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'Hello there')
    fake_chat.on_ask = lambda do |chat, prompt|
      chat.reply_content = "Received: #{prompt}"
    end

    result = described_class.new(assistant: assistant, conversation: conversation).perform

    expect(result).to eq('Received: Hello there')
  end
end
