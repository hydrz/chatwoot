require 'rails_helper'

RSpec.describe Captain::Tools::HandoffTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let(:tool) { described_class.new(assistant, conversation: conversation) }

  it 'describes the optional reason parameter' do
    expect(tool.name).to eq('handoff')
    expect(tool.parameters_schema.fetch('properties')).to have_key('reason')
  end

  it 'hands off the conversation and leaves a private note' do
    result = tool.execute(reason: 'No FAQ match')

    expect(result).to eq('Conversation handed off to a human agent')
    expect(conversation.reload).to be_open
    note = conversation.messages.where(private: true).last
    expect(note.content).to include('AI handoff')
    expect(note.content).to include('No FAQ match')
    expect(note.sender).to eq(assistant)
    expect(note).to be_outgoing
  end

  it 'does not hand off a conversation twice' do
    conversation.open!
    tool.execute(reason: 'No FAQ match')

    expect(conversation.messages.where(private: true)).to be_empty
  end
end
