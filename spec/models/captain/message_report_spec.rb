require 'rails_helper'

RSpec.describe Captain::MessageReport, type: :model do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:message) do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing)
  end

  it 'derives account and conversation from the message' do
    report = described_class.new(message: message, user: user, report_reason: 'incorrect_information')

    expect(report).to be_valid
    expect(report.account).to eq(account)
    expect(report.conversation).to eq(conversation)
  end

  it 'rejects messages from another account' do
    other_message = create(:message)
    report = described_class.new(account: account, conversation: conversation, message: other_message,
                                 user: user, report_reason: 'other')

    expect(report).not_to be_valid
    expect(report.errors[:message]).to be_present
  end

  it 'requires a report reason' do
    report = described_class.new(message: message, user: user, report_reason: '')
    expect(report).not_to be_valid
  end
end
