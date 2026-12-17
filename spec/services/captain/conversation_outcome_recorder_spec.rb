require 'rails_helper'

RSpec.describe Captain::ConversationOutcomeRecorder, type: :service do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:recorder) { described_class.new(assistant: assistant, conversation: conversation) }

  it 'upserts an outcome and counts assistant replies' do
    recorder.record_reply!
    recorder.record_reply!

    outcome = ConversationOutcome.find_by!(conversation_id: conversation.id)
    expect(outcome).to have_attributes(
      account_id: account.id, assistant_id: assistant.id, inbox_id: inbox.id,
      captain_reply_count: 2
    )
    expect(outcome.first_captain_reply_at).to be_present
    expect(outcome.last_captain_reply_at).to be_present
  end

  it 'records handoff time and category' do
    recorder.record_handoff!(reason_category: 'policy_restriction')

    outcome = ConversationOutcome.find_by!(conversation_id: conversation.id)
    expect(outcome.handoff_at).to be_present
    expect(outcome.handoff_reason_category).to eq('policy_restriction')
  end
end
