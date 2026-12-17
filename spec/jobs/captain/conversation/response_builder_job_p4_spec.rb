require 'rails_helper'

RSpec.describe Captain::Conversation::ResponseBuilderJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let!(:incoming_message) do
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'Hello there')
  end

  before do
    runner = instance_double(Captain::Assistant::AgentRunnerService, generate_response: 'Here is your answer.')
    allow(Captain::Assistant::AgentRunnerService).to receive(:new).and_return(runner)
  end

  it 'records the conversation outcome and reply count after a successful reply' do
    described_class.perform_now(conversation, assistant, incoming_message.id)

    outcome = ConversationOutcome.find_by!(conversation_id: conversation.id)
    expect(outcome).to have_attributes(
      account_id: account.id, assistant_id: assistant.id, inbox_id: inbox.id,
      captain_reply_count: 1
    )
    expect(outcome.first_captain_reply_at).to be_present
    expect(outcome.last_captain_reply_at).to be_present
  end

  it 'sends the welcome message once before the first formal reply' do
    assistant.update!(config: assistant.config.merge('welcome_message' => 'Welcome to support!'))

    described_class.perform_now(conversation, assistant, incoming_message.id)
    described_class.perform_now(conversation, assistant, incoming_message.id)

    public_messages = conversation.messages.where(message_type: :outgoing, private: false).order(:id)
    expect(public_messages.pluck(:content)).to eq(['Welcome to support!', 'Here is your answer.', 'Here is your answer.'])
  end
end
