FactoryBot.define do
  factory :captain_mcp_tool, class: 'Captain::McpTool' do
    association :mcp_server, factory: :captain_mcp_server
    account { mcp_server.account }
    sequence(:name) { |n| "tool_#{n}" }
    captain_name { nil }
    approved_definition do
      {
        'name' => name,
        'description' => "Run #{name}",
        'input_schema' => { 'type' => 'object', 'properties' => {}, 'required' => [] },
        'annotations' => {},
        'read_only' => false
      }
    end
    approved_digest { Captain::McpToolSynchronizer.digest_for(approved_definition) }
    param_sources { {} }
    settings { {} }
    enabled { true }
    review_state { 'current' }
  end
end
