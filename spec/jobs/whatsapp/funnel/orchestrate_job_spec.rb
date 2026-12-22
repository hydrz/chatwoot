require 'rails_helper'

RSpec.describe Whatsapp::Funnel::OrchestrateJob do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, phone_number: '+14155550199') }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox) }
  let(:conversation) do
    create(
      :conversation,
      account: account,
      inbox: inbox,
      contact: contact,
      contact_inbox: contact_inbox,
      additional_attributes: { 'existing_key' => 'keep_me' }
    )
  end
  let(:incoming_message) do
    create(
      :message,
      account: account,
      inbox: inbox,
      conversation: conversation,
      sender: contact,
      message_type: :incoming,
      content: 'Hi there REF:LAB-2026, please send your catalog.'
    )
  end
  let(:platform_client) { instance_double(Whatsapp::Funnel::PlatformClient) }
  let(:pdf_url) { 'https://amivalis.test/catalog.pdf' }
  let(:pdf_bytes) { "%PDF-1.4\n%fake catalog\n" }
  let(:catalog_link_url) { 'https://peptides.amivalis.com/?t=tok_abc123' }
  let(:env_vars) do
    {
      AMIVALIS_FUNNEL_SERVICE_KEY: 'test-key',
      AMIVALIS_FUNNEL_INBOX_IDS: inbox.id.to_s,
      AMIVALIS_CATALOG_PDF_URL: pdf_url
    }
  end

  before do
    allow(Whatsapp::Funnel::PlatformClient).to receive(:new).and_return(platform_client)
  end

  describe '#perform' do
    context 'when all steps succeed' do
      before do
        stub_request(:get, pdf_url)
          .to_return(status: 200, body: pdf_bytes, headers: { 'Content-Type' => 'application/pdf' })
        allow(platform_client).to receive(:intake).and_return('customerId' => 'cust_42', 'touchId' => 'touch_1', 'auditId' => 'audit_1')
        allow(platform_client).to receive(:record_step).and_return('auditId' => 'audit_step')
        allow(platform_client).to receive(:issue_link_token).and_return(
          'token' => 'tok_abc123',
          'url' => catalog_link_url,
          'expiresAt' => '2026-01-21T00:00:00Z'
        )
      end

      it 'sends 6 outgoing messages in order including the catalog PDF attachment and link' do
        with_modified_env(env_vars) { described_class.perform_now(incoming_message.id) }

        outgoing = conversation.reload.messages.outgoing.where(private: false).reorder(:id).to_a
        contents = outgoing.map(&:content)
        expect(contents).to eq(
          [
            described_class::IDENTITY_QUESTION,
            *described_class::NOTICES,
            described_class::CATALOG_PDF_MESSAGE,
            format(described_class::CATALOG_LINK_TEMPLATE, url: catalog_link_url)
          ]
        )

        attachment = outgoing[4].attachments.first
        expect(attachment.file).to be_attached
        expect(attachment.file.filename.to_s).to eq('amivalis-research-peptide-catalog.pdf')
        expect(attachment.file.content_type).to eq('application/pdf')
        expect(attachment.file.blob.open(&:read)).to eq(pdf_bytes)
      end

      it 'calls intake with ref, records all funnel steps, and moves stage from started to completed' do
        stage_during_intake = nil

        expect(platform_client).to receive(:intake).with(
          phone: '+14155550199',
          chatwoot_conversation_id: conversation.id,
          chatwoot_contact_id: contact.id,
          ref_code: 'LAB-2026',
          campaign: nil,
          first_message: incoming_message.content
        ) do
          stage_during_intake = conversation.reload.additional_attributes['wa_funnel_stage']
          { 'customerId' => 'cust_42', 'touchId' => 'touch_1', 'auditId' => 'audit_1' }
        end

        expect(platform_client).to receive(:record_step).with(
          chatwoot_conversation_id: conversation.id,
          step: 'notices_sent',
          payload: hash_including(messageIds: satisfy { |ids| ids.is_a?(Array) && ids.size == 3 && ids.all?(Integer) })
        ).and_return('auditId' => 'audit_2')

        expect(platform_client).to receive(:record_step).with(
          chatwoot_conversation_id: conversation.id,
          step: 'pdf_sent',
          payload: hash_including(messageId: kind_of(Integer))
        ).and_return('auditId' => 'audit_3')

        expect(platform_client).to receive(:issue_link_token).with(
          customer_id: 'cust_42',
          ref_code: 'LAB-2026',
          campaign: nil
        ).and_return('token' => 'tok_abc123', 'url' => catalog_link_url)

        expect(platform_client).to receive(:record_step).with(
          chatwoot_conversation_id: conversation.id,
          step: 'link_sent',
          payload: satisfy { |payload| payload[:sentAt].present? && !payload.key?(:linkTokenId) && !payload.key?(:pdf_error) }
        ).and_return('auditId' => 'audit_4')

        with_modified_env(env_vars) { described_class.perform_now(incoming_message.id) }

        expect(stage_during_intake).to eq('started')
        expect(conversation.reload.additional_attributes).to include(
          'existing_key' => 'keep_me',
          'wa_funnel_stage' => 'completed',
          'wa_funnel_ref_code' => 'LAB-2026',
          'wa_funnel_started_at' => be_present
        )
      end
    end

    context 'when PDF download fails' do
      before do
        stub_request(:get, pdf_url).to_return(status: 503, body: 'Service Unavailable')
      end

      it 'skips PDF message, records pdf_error on link_sent, and still sends the link' do
        allow(platform_client).to receive(:intake).and_return('customerId' => 'cust_42')
        allow(platform_client).to receive(:record_step).with(
          chatwoot_conversation_id: conversation.id,
          step: 'notices_sent',
          payload: anything
        ).and_return('auditId' => 'audit_2')
        allow(platform_client).to receive(:issue_link_token).and_return('url' => catalog_link_url)

        expect(platform_client).not_to receive(:record_step).with(
          chatwoot_conversation_id: conversation.id,
          step: 'pdf_sent',
          payload: anything
        )
        expect(platform_client).to receive(:record_step).with(
          chatwoot_conversation_id: conversation.id,
          step: 'link_sent',
          payload: hash_including(sentAt: kind_of(String), pdf_error: include('PlatformError'))
        ).and_return('auditId' => 'audit_4')

        with_modified_env(env_vars) do
          expect { described_class.perform_now(incoming_message.id) }.not_to raise_error
        end

        outgoing = conversation.reload.messages.outgoing.where(private: false).reorder(:id).to_a
        expect(outgoing.size).to eq(5)
        expect(outgoing.last.content).to include(catalog_link_url)
        expect(conversation.additional_attributes['wa_funnel_stage']).to eq('completed')
      end
    end

    context 'when intake fails' do
      before do
        stub_request(:get, pdf_url)
          .to_return(status: 200, body: pdf_bytes, headers: { 'Content-Type' => 'application/pdf' })
      end

      it 'logs a private note and continues sending notices, PDF, and link with nil customer_id' do
        allow(platform_client).to receive(:intake).and_raise(Whatsapp::Funnel::PlatformError, 'intake down')
        allow(platform_client).to receive(:record_step).and_return('auditId' => 'audit_x')
        expect(platform_client).to receive(:issue_link_token).with(
          customer_id: nil,
          ref_code: 'LAB-2026',
          campaign: nil
        ).and_return('url' => catalog_link_url)

        with_modified_env(env_vars) do
          expect { described_class.perform_now(incoming_message.id) }.not_to raise_error
        end

        outgoing = conversation.reload.messages.outgoing.where(private: false).reorder(:id).to_a
        expect(outgoing.size).to eq(6)
        expect(conversation.messages.where(private: true).last.content).to include('step intake')
        expect(conversation.additional_attributes['wa_funnel_stage']).to eq('failed:intake')
      end
    end

    context 'when funnel stage is already set' do
      it 'skips execution to avoid duplicate messages' do
        conversation.update!(additional_attributes: { 'wa_funnel_stage' => 'started' })
        expect(platform_client).not_to receive(:intake)

        with_modified_env(env_vars) do
          described_class.perform_now(incoming_message.id)
        end

        expect(conversation.reload.messages.outgoing.count).to eq(0)
      end
    end

    context 'when service key is not configured' do
      it 'logs a warning and skips without sending messages' do
        expect(Rails.logger).to receive(:warn).with(/AMIVALIS_FUNNEL_SERVICE_KEY/)
        expect(platform_client).not_to receive(:intake)

        with_modified_env(AMIVALIS_FUNNEL_SERVICE_KEY: nil, AMIVALIS_FUNNEL_INBOX_IDS: inbox.id.to_s) do
          described_class.perform_now(incoming_message.id)
        end

        expect(conversation.reload.messages.outgoing.count).to eq(0)
      end
    end
  end
end
