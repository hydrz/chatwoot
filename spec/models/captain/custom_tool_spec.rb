require 'rails_helper'

RSpec.describe Captain::CustomTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }

  def build_tool(**attrs)
    build(:captain_custom_tool, account: account, assistant: assistant, **attrs)
  end

  it 'generates a custom_ prefixed slug from the title' do
    tool = build_tool(title: 'Get Order History', slug: nil)

    expect(tool).to be_valid
    expect(tool.slug).to eq('custom_get_order_history')
  end

  it 'validates slug format, http method, auth type, title, and endpoint' do
    expect(build_tool(slug: 'Bad-Slug')).not_to be_valid
    expect(build_tool(http_method: 'TRACE')).not_to be_valid
    expect(build_tool(auth_type: 'oauth')).not_to be_valid
    expect(build_tool(title: '')).not_to be_valid
    expect(build_tool(endpoint_url: '')).not_to be_valid
  end

  it 'requires unique slugs per assistant or account-global scope' do
    create(:captain_custom_tool, account: account, assistant: assistant, slug: 'lookup_order')

    expect(build_tool(slug: 'lookup_order')).not_to be_valid
    expect(build_tool(slug: 'lookup_order', assistant: create(:captain_assistant, account: account))).to be_valid

    create(:captain_custom_tool, account: account, assistant: nil, slug: 'global_lookup')
    expect(build_tool(slug: 'global_lookup', assistant: nil)).not_to be_valid
  end

  it 'requires the assistant to belong to the same account' do
    other_assistant = create(:captain_assistant)
    expect(build_tool(assistant: other_assistant)).not_to be_valid
  end

  it 'exposes the enabled scope' do
    enabled = create(:captain_custom_tool, account: account, assistant: assistant, enabled: true)
    disabled = create(:captain_custom_tool, account: account, assistant: assistant, enabled: false)

    expect(described_class.enabled).to contain_exactly(enabled)
    expect(disabled).not_to be_enabled
  end
end
