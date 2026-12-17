require 'rails_helper'

RSpec.describe Captain::McpServer, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }

  def build_server(**attrs)
    build(:captain_mcp_server, assistant: assistant, account: account, **attrs)
  end

  it 'validates required fields, HTTP(S) URLs, and auth types' do
    expect(build_server).to be_valid
    expect(build_server(name: '')).not_to be_valid
    expect(build_server(url: '')).not_to be_valid
    expect(build_server(url: 'ftp://example.com/mcp')).not_to be_valid
    expect(build_server(url: 'not a url')).not_to be_valid

    %w[none bearer api_key oauth2].each do |auth_type|
      expect(build_server(auth_type: auth_type)).to be_valid
    end
    expect(build_server(auth_type: 'token')).not_to be_valid
  end

  it 'requires the assistant to belong to the same account' do
    foreign_assistant = create(:captain_assistant)
    expect(build_server(assistant: foreign_assistant)).not_to be_valid
  end

  it 'generates legal captain tool names' do
    server = create(:captain_mcp_server, account: account, assistant: assistant)
    tool = create(:captain_mcp_tool, mcp_server: server, account: account, name: 'get customer!', captain_name: nil)

    expect(tool.captain_name).to eq("mcp_#{server.id}_get_customer")
  end
end
