require 'rails_helper'

RSpec.describe Captain::Tools::HandoffTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) do
    create(:captain_assistant, account: account, config: { 'handoff_message' => 'Connecting you to a human agent now.' })
  end
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:tool) { described_class.new(assistant, conversation: conversation) }

  it 'sends handoff_message before the private note and records the outcome category' do
    tool.execute(reason: 'Policy issue', reason_category: 'policy_restriction')

    expect(conversation.reload).to be_open
    handoff_message = conversation.messages.where(message_type: :outgoing, private: false).last
    note = conversation.messages.where(private: true).last
    expect(handoff_message.content).to eq('Connecting you to a human agent now.')
    expect(handoff_message.sender).to eq(assistant)
    expect(handoff_message.id).to be < note.id
    expect(note.content).to include('AI handoff')

    outcome = ConversationOutcome.find_by!(conversation_id: conversation.id)
    expect(outcome.handoff_at).to be_present
    expect(outcome.handoff_reason_category).to eq('policy_restriction')
  end

  it 'defaults the handoff category to missing_knowledge' do
    tool.execute(reason: 'No answer')

    outcome = ConversationOutcome.find_by!(conversation_id: conversation.id)
    expect(outcome.handoff_reason_category).to eq('missing_knowledge')
  end
end
