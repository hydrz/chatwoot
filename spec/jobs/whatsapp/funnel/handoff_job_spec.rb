require 'rails_helper'

RSpec.describe Whatsapp::Funnel::HandoffJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let(:conversation) do
    create(
      :conversation,
      account: account,
      inbox: inbox,
      contact: contact,
      contact_inbox: contact_inbox,
      additional_attributes: { 'wa_funnel_stage' => 'completed' }
    )
  end
  let(:platform_client) { instance_double(Whatsapp::Funnel::PlatformClient) }
  let(:env_vars) do
    {
      AMIVALIS_FUNNEL_SERVICE_KEY: 'test-key',
      AMIVALIS_FUNNEL_INBOX_IDS: inbox.id.to_s
    }
  end

  before do
    allow(Whatsapp::Funnel::PlatformClient).to receive(:new).and_return(platform_client)
  end

  describe '#perform' do
    it 'labels the conversation, adds a private note, updates attributes, and records handoff_requested' do
      message = create(
        :message,
        account: account,
        inbox: inbox,
        conversation: conversation,
        sender: contact,
        message_type: :incoming,
        content: 'Do you carry semaglutide?'
      )

      expect(platform_client).to receive(:record_step).with(
        chatwoot_conversation_id: conversation.id,
        step: 'handoff_requested',
        payload: { rule: 'tier_c:semaglutide', messageId: message.id }
      ).and_return('auditId' => 'audit_9')

      with_modified_env(env_vars) do
        described_class.perform_now(message.id)
      end

      conversation.reload
      expect(conversation.label_list).to include('human-handoff')
      expect(conversation.additional_attributes).to include(
        'wa_funnel_stage' => 'completed',
        'wa_funnel_handoff' => true,
        'wa_funnel_handoff_reason' => 'tier_c:semaglutide'
      )
      expect(conversation.messages.where(private: true).last.content).to include('tier_c:semaglutide')
    end

    it 'does not duplicate handoff if conversation was already flagged' do
      conversation.update!(additional_attributes: { 'wa_funnel_handoff' => true })
      message = create(
        :message,
        account: account,
        inbox: inbox,
        conversation: conversation,
        sender: contact,
        message_type: :incoming,
        content: 'Need 500 vials wholesale'
      )

      expect(platform_client).not_to receive(:record_step)

      with_modified_env(env_vars) do
        described_class.perform_now(message.id)
      end

      expect(conversation.reload.label_list).not_to include('human-handoff')
      expect(conversation.messages.where(private: true).count).to eq(0)
    end

    it 'does nothing when no handoff rule matches' do
      message = create(
        :message,
        account: account,
        inbox: inbox,
        conversation: conversation,
        sender: contact,
        message_type: :incoming,
        content: 'Thank you for the catalog!'
      )

      expect(platform_client).not_to receive(:record_step)

      with_modified_env(env_vars) do
        described_class.perform_now(message.id)
      end

      expect(conversation.reload.additional_attributes['wa_funnel_handoff']).to be_nil
    end
  end
end
