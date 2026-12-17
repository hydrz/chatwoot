require 'rails_helper'

RSpec.describe Captain::AgentSession, type: :model do
  it 'stores the final action in the run context meta entry' do
    session = create(:captain_agent_session, run_context: [
                      { 'role' => 'assistant', 'agent_name' => 'chatwoot_assistant', 'tool_calls' => [] },
                      { 'role' => 'meta', 'final_action' => 'replied' }
                    ])

    expect(session.final_action).to eq('replied')
  end

  it 'is valid with the default factory' do
    session = build(:captain_agent_session, account: create(:account),
                                            assistant: nil, subject: create(:conversation))
    session.assistant = create(:captain_assistant, account: session.account)

    expect(session).to be_valid
  end
end
