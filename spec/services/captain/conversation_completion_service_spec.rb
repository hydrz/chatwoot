require 'rails_helper'

RSpec.describe Captain::ConversationCompletionService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:fake_chat) { FakeLlmChat.new }

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original
  end

  it 'returns the evaluated outcome' do
    fake_chat.reply_content = '{"outcome":"waiting"}'

    expect(described_class.new(conversation: conversation, assistant: assistant).perform).to eq('waiting')
    expect(Llm::FeatureRouter).to have_received(:resolve)
      .with(feature: 'conversation_completion', account: account)
  end

  it 'returns nil for an invalid response' do
    fake_chat.reply_content = '{"outcome":"unknown"}'

    expect(described_class.new(conversation: conversation, assistant: assistant).perform).to be_nil
  end
end
