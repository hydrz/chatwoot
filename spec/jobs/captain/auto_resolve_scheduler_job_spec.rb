require 'rails_helper'

RSpec.describe Captain::AutoResolveSchedulerJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }

  before { create(:captain_inbox, captain_assistant: assistant, inbox: inbox) }

  it 'fans out to captain-active inboxes' do
    unbound_inbox = create(:inbox, account: account)

    expect do
      described_class.perform_now
    end.to have_enqueued_job(Captain::InboxAutoResolveJob).with(inbox)
    expect(Captain::InboxAutoResolveJob).not_to have_been_enqueued.with(unbound_inbox)
  end
end
