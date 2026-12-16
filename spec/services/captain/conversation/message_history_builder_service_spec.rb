require 'rails_helper'

RSpec.describe Captain::Conversation::MessageHistoryBuilderService, type: :service do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  it 'builds chronological user and assistant messages from public messages' do
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'First question')
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :outgoing, content: 'First answer')
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :outgoing, content: 'Internal note', private: true)

    history = described_class.new(conversation: conversation).perform

    expect(history).to eq([
                            { role: 'user', content: 'First question' },
                            { role: 'assistant', content: 'First answer' }
                          ])
  end

  it 'limits the history to the most recent messages' do
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'Old message')
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'New message')

    history = described_class.new(conversation: conversation, limit: 1).perform

    expect(history).to eq([{ role: 'user', content: 'New message' }])
  end
end
