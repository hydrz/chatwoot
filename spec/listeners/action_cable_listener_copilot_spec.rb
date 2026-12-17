require 'rails_helper'

RSpec.describe ActionCableListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:thread) { create(:captain_copilot_thread, account: account, user: user) }

  before do
    Current.user = nil
    Current.account = nil
  end

  it 'broadcasts copilot.message.created to the thread user token with the message payload' do
    message = thread.messages.create!(account: account, message_type: :assistant,
                                      message: { 'content' => 'Answer', 'status' => 'completed' })
    event = Events::Base.new(Events::Types::COPILOT_MESSAGE_CREATED, Time.zone.now, message: message)

    expect(ActionCableBroadcastJob).to receive(:perform_later).with(
      [user.pubsub_token],
      'copilot.message.created',
      message.push_event_data.merge(account_id: account.id)
    )

    listener.copilot_message_created(event)
  end

  it 'broadcasts copilot.message.updated with the upsertable message shape' do
    message = thread.messages.create!(account: account, message_type: :assistant,
                                      message: { 'content' => 'Answer', 'status' => 'completed' })
    event = Events::Base.new(Events::Types::COPILOT_MESSAGE_UPDATED, Time.zone.now, message: message)
    allow(ActionCableBroadcastJob).to receive(:perform_later)

    listener.copilot_message_updated(event)

    expect(ActionCableBroadcastJob).to have_received(:perform_later).with(
      [user.pubsub_token],
      'copilot.message.updated',
      hash_including(
        id: message.id,
        message_type: 'assistant',
        copilot_thread: hash_including(id: thread.id),
        message: { 'content' => 'Answer', 'status' => 'completed' },
        account_id: account.id
      )
    )
  end
end
