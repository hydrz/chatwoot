FactoryBot.define do
  factory :captain_mcp_server, class: 'Captain::McpServer' do
    association :assistant, factory: :captain_assistant
    account { assistant.account }
    sequence(:name) { |n| "MCP Server #{n}" }
    sequence(:url) { |n| "https://mcp#{n}.example.com/mcp" }
    auth_type { 'none' }
    auth_header { nil }
    auth_config { {} }
    oauth_credentials { {} }
    status { 'active' }
    enabled { true }
  end
end
