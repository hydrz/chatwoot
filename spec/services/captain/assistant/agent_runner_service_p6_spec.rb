require 'rails_helper'

RSpec.describe Captain::Assistant::AgentRunnerService, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account, config: { 'product_name' => 'Acme' }) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:url) { 'https://mcp.example.com/mcp' }
  let(:fake_server) do
    FakeMcpServer.new(name: 'Invoicely').tap do |server|
      server.tools = [{ 'name' => 'get_customer', 'description' => 'Find a customer' }]
      server.call_text = 'Customer found'
    end
  end

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  def create_approved_tool(server)
    definition = Captain::McpToolSynchronizer.new(server: server).normalize_definition(
      { 'name' => 'get_customer', 'description' => 'Find a customer',
        'inputSchema' => { 'type' => 'object', 'properties' => { 'email' => { 'type' => 'string' } } } }
    )
    create(:captain_mcp_tool, mcp_server: server, account: account, name: 'get_customer',
                              captain_name: "mcp_#{server.id}_get_customer",
                              approved_definition: definition,
                              approved_digest: Captain::McpToolSynchronizer.digest_for(definition))
  end

  it 'registers approved tools without network calls and executes them with call logging' do
    server = create(:captain_mcp_server, assistant: assistant, account: account, url: url, name: 'Invoicely')
    tool = create_approved_tool(server)
    stub_request(:post, url).to_rack(fake_server)
    fake_chat.on_ask = lambda do |chat, _prompt|
      mcp_tool = chat.tools.find { |registered| registered.name == "mcp_#{server.id}_get_customer" }
      result = mcp_tool.execute(email: 'customer@example.com')
      chat.reply_content = "MCP result: #{result}"
    end

    result = Captain::Assistant::AgentRunnerService.new(assistant: assistant, conversation: conversation)
                                                   .generate_response(message_history: [{ role: 'user', content: 'Find me' }])

    expect(result).to eq('MCP result: Customer found')
    expect(Captain::McpToolCall.count).to eq(1)
    call = Captain::McpToolCall.last
    expect(call).to have_attributes(name: 'get_customer', status: 'completed', mcp_tool_id: tool.id,
                                    mcp_server_id: server.id, result: 'Customer found')
    expect(call.arguments).to include('email' => 'customer@example.com')
  end

  it 'registers tools server-side only without making network calls' do
    server = create(:captain_mcp_server, assistant: assistant, account: account, name: 'Offline')
    server.update_columns(url: 'https://offline.example.com/mcp')
    create_approved_tool(server)
    fake_chat.reply_content = 'Normal reply'

    result = Captain::Assistant::AgentRunnerService.new(assistant: assistant, conversation: conversation)
                                                   .generate_response(message_history: [{ role: 'user', content: 'Hi' }])

    expect(result).to eq('Normal reply')
    expect(Captain::McpToolCall.count).to eq(0)
  end

  it 'returns an error text to the model when the MCP server fails' do
    server = create(:captain_mcp_server, assistant: assistant, account: account, url: url, name: 'Broken')
    create_approved_tool(server)
    fake_server.fails = true
    stub_request(:post, url).to_rack(fake_server)
    fake_chat.on_ask = lambda do |chat, _prompt|
      mcp_tool = chat.tools.find { |registered| registered.name == "mcp_#{server.id}_get_customer" }
      result = mcp_tool.execute(email: 'customer@example.com')
      chat.reply_content = "Handled error: #{result}"
    end

    result = Captain::Assistant::AgentRunnerService.new(assistant: assistant, conversation: conversation)
                                                   .generate_response(message_history: [{ role: 'user', content: 'Find me' }])

    expect(result).to include('Handled error: MCP tool error')
    expect(conversation.reload).to be_pending
    call = Captain::McpToolCall.last
    expect(call).to have_attributes(status: 'failed')
    expect(call.error).to include('HTTP 500')
  end
end
