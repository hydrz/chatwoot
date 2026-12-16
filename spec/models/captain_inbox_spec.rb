require 'rails_helper'

RSpec.describe CaptainInbox, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }

  it 'binds an assistant to an inbox' do
    captain_inbox = create(:captain_inbox, captain_assistant: assistant, inbox: inbox)

    expect(captain_inbox).to be_persisted
    expect(inbox.reload.captain_assistant).to eq(assistant)
  end

  it 'does not allow the same inbox to bind to multiple assistants' do
    create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
    second_assistant = create(:captain_assistant, account: account)
    duplicate = build(:captain_inbox, captain_assistant: second_assistant, inbox: inbox)

    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:inbox_id]).to be_present
  end

  it 'rejects an inbox from another account' do
    other_inbox = create(:inbox, account: create(:account))
    captain_inbox = build(:captain_inbox, captain_assistant: assistant, inbox: other_inbox)

    expect(captain_inbox).not_to be_valid
    expect(captain_inbox.errors[:inbox]).to be_present
  end

  describe 'inbox captain status' do
    it 'is active when an assistant is bound' do
      create(:captain_inbox, captain_assistant: assistant, inbox: inbox)

      expect(inbox.reload.captain_active?).to be(true)
    end

    it 'is not active without a bound assistant' do
      expect(inbox.captain_active?).to be(false)
    end
  end
end
