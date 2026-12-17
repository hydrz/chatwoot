FactoryBot.define do
  factory :captain_mcp_tool_call, class: 'Captain::McpToolCall' do
    account
    association :assistant, factory: :captain_assistant, account: account
    association :mcp_server, factory: :captain_mcp_server, assistant: assistant, account: account
    mcp_tool { association :captain_mcp_tool, mcp_server: mcp_server, account: account }
    sequence(:name) { |n| "tool_#{n}" }
    arguments { {} }
    result { 'ok' }
    status { 'completed' }
    duration_ms { 12 }
  end
end
