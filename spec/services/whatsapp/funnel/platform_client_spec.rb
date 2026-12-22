require 'rails_helper'

RSpec.describe Whatsapp::Funnel::PlatformClient do
  let(:base_url) { 'https://amivalis.test' }
  let(:service_key) { 'test-key' }
  let(:client) { described_class.new(base_url: base_url, service_key: service_key) }

  describe '#intake' do
    it 'posts intake payload with x-service-key header and returns parsed JSON' do
      stub = stub_request(:post, "#{base_url}/api/v1/whatsapp-funnel/intake")
             .with(
               headers: { 'x-service-key' => service_key, 'Content-Type' => 'application/json' },
               body: {
                 phone: '+447546309637',
                 chatwootConversationId: 42,
                 chatwootContactId: 99,
                 refCode: 'LAB01',
                 campaign: nil,
                 firstMessage: 'Hello REF:LAB01'
               }.to_json
             )
             .to_return(
               status: 200,
               body: { customerId: 'cust_1', touchId: 'touch_1', auditId: 'audit_1' }.to_json,
               headers: { 'Content-Type' => 'application/json' }
             )

      result = client.intake(
        phone: '+447546309637',
        chatwoot_conversation_id: 42,
        chatwoot_contact_id: 99,
        ref_code: 'LAB01',
        campaign: nil,
        first_message: 'Hello REF:LAB01'
      )

      expect(stub).to have_been_requested
      expect(result).to eq('customerId' => 'cust_1', 'touchId' => 'touch_1', 'auditId' => 'audit_1')
    end
  end

  describe '#issue_link_token' do
    it 'posts link token request and returns parsed JSON on 201' do
      stub = stub_request(:post, "#{base_url}/api/v1/whatsapp-funnel/link-tokens")
             .with(
               headers: { 'x-service-key' => service_key },
               body: {
                 customerId: 'cust_1',
                 source: 'wa_ref',
                 refCode: 'LAB01',
                 campaign: nil
               }.to_json
             )
             .to_return(
               status: 201,
               body: { token: 'tok_123', url: 'https://peptides.amivalis.com/?t=tok_123', expiresAt: '2026-01-21T00:00:00Z' }.to_json,
               headers: { 'Content-Type' => 'application/json' }
             )

      result = client.issue_link_token(customer_id: 'cust_1', ref_code: 'LAB01', campaign: nil)

      expect(stub).to have_been_requested
      expect(result['url']).to eq('https://peptides.amivalis.com/?t=tok_123')
    end
  end

  describe '#record_step' do
    it 'posts step payload and returns parsed JSON' do
      stub = stub_request(:post, "#{base_url}/api/v1/whatsapp-funnel/steps")
             .with(
               headers: { 'x-service-key' => service_key },
               body: {
                 chatwootConversationId: 42,
                 step: 'notices_sent',
                 payload: { messageIds: [1, 2, 3] }
               }.to_json
             )
             .to_return(
               status: 200,
               body: { auditId: 'audit_2' }.to_json,
               headers: { 'Content-Type' => 'application/json' }
             )

      result = client.record_step(chatwoot_conversation_id: 42, step: 'notices_sent', payload: { messageIds: [1, 2, 3] })

      expect(stub).to have_been_requested
      expect(result).to eq('auditId' => 'audit_2')
    end
  end

  describe 'error handling' do
    it 'raises PlatformError on non-2xx responses' do
      stub_request(:post, "#{base_url}/api/v1/whatsapp-funnel/steps")
        .to_return(status: 502, body: 'Bad Gateway')

      error = nil
      begin
        client.record_step(chatwoot_conversation_id: 42, step: 'pdf_sent', payload: {})
      rescue Whatsapp::Funnel::PlatformError => e
        error = e
      end

      expect(error).to be_a(Whatsapp::Funnel::PlatformError)
      expect(error.status).to eq(502)
      expect(error.body).to eq('Bad Gateway')
    end

    it 'raises PlatformError on network timeouts' do
      stub_request(:post, "#{base_url}/api/v1/whatsapp-funnel/steps").to_timeout

      expect do
        client.record_step(chatwoot_conversation_id: 42, step: 'pdf_sent', payload: {})
      end.to raise_error(Whatsapp::Funnel::PlatformError, /request failed/)
    end

    it 'raises PlatformError when service key is blank' do
      unconfigured_client = described_class.new(base_url: base_url, service_key: '')

      expect do
        unconfigured_client.record_step(chatwoot_conversation_id: 42, step: 'pdf_sent', payload: {})
      end.to raise_error(Whatsapp::Funnel::PlatformError, /not configured/)
    end
  end
end
