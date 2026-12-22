require 'rails_helper'

RSpec.describe WhatsappFunnelListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:target_inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: target_inbox, contact: contact) }
  let(:env_vars) do
    {
      AMIVALIS_FUNNEL_SERVICE_KEY: 'test-key',
      AMIVALIS_FUNNEL_INBOX_IDS: target_inbox.id.to_s
    }
  end

  def build_event(message)
    Events::Base.new('message.created', Time.zone.now, message: message)
  end

  describe '#message_created' do
    it 'enqueues both OrchestrateJob and HandoffJob for a first incoming message in a target inbox' do
      message = create(
        :message,
        account: account,
        inbox: target_inbox,
        conversation: conversation,
        sender: contact,
        message_type: :incoming
      )

      with_modified_env(env_vars) do
        expect do
          listener.message_created(build_event(message))
        end.to have_enqueued_job(Whatsapp::Funnel::OrchestrateJob).with(message.id)
               .and have_enqueued_job(Whatsapp::Funnel::HandoffJob).with(message.id)
      end
    end

    it 'does not enqueue jobs for a non-target inbox' do
      other_conversation = create(:conversation, account: account, inbox: other_inbox, contact: contact)
      message = create(
        :message,
        account: account,
        inbox: other_inbox,
        conversation: other_conversation,
        sender: contact,
        message_type: :incoming
      )

      with_modified_env(env_vars) do
        expect do
          listener.message_created(build_event(message))
        end.not_to have_enqueued_job(Whatsapp::Funnel::OrchestrateJob)
        expect(Whatsapp::Funnel::HandoffJob).not_to have_been_enqueued
      end
    end

    it 'does not re-enqueue OrchestrateJob when wa_funnel_stage is already set, but still enqueues HandoffJob' do
      conversation.update!(additional_attributes: { 'wa_funnel_stage' => 'completed' })
      message = create(
        :message,
        account: account,
        inbox: target_inbox,
        conversation: conversation,
        sender: contact,
        message_type: :incoming
      )

      with_modified_env(env_vars) do
        expect do
          listener.message_created(build_event(message))
        end.to have_enqueued_job(Whatsapp::Funnel::HandoffJob).with(message.id)
        expect(Whatsapp::Funnel::OrchestrateJob).not_to have_been_enqueued
      end
    end

    it 'does not enqueue jobs for outgoing or private messages' do
      outgoing_message = create(
        :message,
        account: account,
        inbox: target_inbox,
        conversation: conversation,
        message_type: :outgoing
      )
      private_message = create(
        :message,
        account: account,
        inbox: target_inbox,
        conversation: conversation,
        message_type: :outgoing,
        private: true
      )

      with_modified_env(env_vars) do
        listener.message_created(build_event(outgoing_message))
        listener.message_created(build_event(private_message))
        expect(Whatsapp::Funnel::OrchestrateJob).not_to have_been_enqueued
        expect(Whatsapp::Funnel::HandoffJob).not_to have_been_enqueued
      end
    end

    it 'warns and skips when service key is not configured' do
      message = create(
        :message,
        account: account,
        inbox: target_inbox,
        conversation: conversation,
        sender: contact,
        message_type: :incoming
      )

      expect(Rails.logger).to receive(:warn).with(/AMIVALIS_FUNNEL_SERVICE_KEY/)

      with_modified_env(AMIVALIS_FUNNEL_SERVICE_KEY: nil, AMIVALIS_FUNNEL_INBOX_IDS: target_inbox.id.to_s) do
        listener.message_created(build_event(message))
        expect(Whatsapp::Funnel::OrchestrateJob).not_to have_been_enqueued
        expect(Whatsapp::Funnel::HandoffJob).not_to have_been_enqueued
      end
    end
  end

  describe 'AsyncDispatcher registration' do
    it 'registers WhatsappFunnelListener in AsyncDispatcher listeners' do
      expect(AsyncDispatcher.new.listeners).to include(described_class.instance)
    end
  end
end
