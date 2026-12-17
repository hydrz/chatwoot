require 'rails_helper'

RSpec.describe Captain::ScenarioToolSuggestionService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:fake_chat) { FakeLlmChat.new }

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original
  end

  it 'suggests matching custom tools from the catalog and excludes linked tools' do
    create(:captain_custom_tool, account: account, assistant: assistant, title: 'Get Order History',
                                 slug: 'custom_get_order_history')
    fake_chat.reply_content = [{ tool_id: 'custom_get_order_history', phrase: 'check order history' }].to_json

    suggestions = described_class.new(assistant: assistant,
                                      instruction: 'Please check order history for this customer').perform

    expect(suggestions).to eq([
                                { tool_id: 'custom_get_order_history', tool_title: 'Get Order History',
                                  phrase: 'check order history' }
                              ])
    expect(Llm::FeatureRouter).to have_received(:resolve)
      .with(feature: 'scenario_tool_suggestion', account: account)
  end

  it 'accepts tool identifiers returned as strings' do
    create(:captain_custom_tool, account: account, assistant: assistant, title: 'Order Status', slug: 'custom_order_status')
    fake_chat.reply_content = ['custom_order_status'].to_json

    suggestions = described_class.new(assistant: assistant, instruction: 'Look at order status').perform

    expect(suggestions.first[:tool_id]).to eq('custom_order_status')
    expect(suggestions.first[:tool_title]).to eq('Order Status')
  end

  it 'returns an empty array when the LLM call fails' do
    create(:captain_custom_tool, account: account, assistant: assistant)
    allow(Llm::Config).to receive(:with_api_key).and_raise(StandardError, 'llm down')

    expect(described_class.new(assistant: assistant, instruction: 'Check the order').perform).to eq([])
  end
end
