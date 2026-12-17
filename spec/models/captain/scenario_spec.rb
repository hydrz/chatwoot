require 'rails_helper'

RSpec.describe Captain::Scenario, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }

  def build_scenario(**attrs)
    build(:captain_scenario, account: account, assistant: assistant, **attrs)
  end

  it 'validates title and instruction presence' do
    expect(build_scenario(title: '', instruction: '')).not_to be_valid
    expect(build_scenario).to be_valid
  end

  it 'requires the assistant to belong to the same account' do
    other_assistant = create(:captain_assistant)
    scenario = build_scenario(assistant: other_assistant)

    expect(scenario).not_to be_valid
    expect(scenario.errors[:assistant]).to be_present
  end

  it 'requires tools to be an array of strings' do
    expect(build_scenario(tools: ['faq_lookup'])).to be_valid
    expect(build_scenario(tools: 'faq_lookup')).not_to be_valid
    expect(build_scenario(tools: [1])).not_to be_valid
  end

  it 'exposes enabled scope and a stable handoff tool name' do
    enabled = create(:captain_scenario, account: account, assistant: assistant, enabled: true)
    disabled = create(:captain_scenario, account: account, assistant: assistant, enabled: false)

    expect(described_class.enabled).to contain_exactly(enabled)
    expect(disabled).not_to be_enabled
    expect(enabled.agent_name).to start_with("scenario_#{enabled.id}_")
    expect(enabled.handoff_tool_name).to eq("handoff_to_#{enabled.agent_name}")
  end
end
