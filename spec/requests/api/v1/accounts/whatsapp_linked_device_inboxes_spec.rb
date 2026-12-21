require 'rails_helper'

RSpec.describe 'WhatsApp linked device inboxes API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:client) { instance_double(Whatsapp::Gateway::Client) }
  let(:instance_name) { 'acct1-inbox1-abc123' }
  let(:qr_base64) { 'data:image/png;base64,qr-code' }
  let(:linked_channel) do
    create(
      :channel_whatsapp,
      account: account,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => 'linked-device-secret' },
      provider_connection: { 'gateway_instance' => instance_name, 'state' => 'connecting' },
      sync_templates: false,
      validate_provider_config: false
    )
  end
  let(:inbox) { linked_channel.inbox }

  around do |example|
    with_modified_env(
      WHATSAPP_GATEWAY_URL: 'http://gateway.test',
      WHATSAPP_GATEWAY_API_KEY: 'gateway-key',
      WHATSAPP_GATEWAY_WEBHOOK_BASE_URL: 'http://rails.test',
      FRONTEND_URL: 'http://frontend.test'
    ) do
      example.run
    end
  end

  before do
    allow(Whatsapp::Gateway::Client).to receive(:new).and_return(client)
  end

  describe 'POST /api/v1/accounts/:account_id/whatsapp_linked_device_inboxes' do
    before do
      allow(client).to receive(:create_instance).and_return('instance' => {})
      allow(client).to receive(:set_webhook).and_return({})
      allow(client).to receive(:fetch_qr).and_return('base64' => qr_base64)
    end

    it 'creates a linked device inbox and returns its initial QR code' do
      post "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes",
           params: { name: 'Support' },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:created)
      body = response.parsed_body
      created_inbox = Inbox.find(body['id'])
      expect(created_inbox.channel).to have_attributes(provider: 'linked_device')
      expect(body).to include(
        'name' => 'Support',
        'state' => 'connecting',
        'qr_base64' => qr_base64
      )
      expect(client).to have_received(:fetch_qr).with(created_inbox.channel.provider_connection['gateway_instance'])
    end

    it 'returns 422 without leaving an inbox when the gateway is not configured' do
      with_modified_env(WHATSAPP_GATEWAY_URL: nil, WHATSAPP_GATEWAY_API_KEY: nil) do
        expect do
          post "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes",
               params: { name: 'Support' },
               headers: admin.create_new_auth_token,
               as: :json
        end.not_to change { [Inbox.count, Channel::Whatsapp.count] }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to be_present
      end
    end

    it 'cleans up the created inbox when fetching the first QR code fails' do
      allow(client).to receive(:fetch_qr).and_raise(Whatsapp::Gateway::ClientError, 'gateway down')

      expect do
        post "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes",
             params: { name: 'Support' },
             headers: admin.create_new_auth_token,
             as: :json
      end.not_to change { [Inbox.count, Channel::Whatsapp.count] }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'gateway down')
    end
  end

  describe 'GET /api/v1/accounts/:account_id/whatsapp_linked_device_inboxes/:id/connection' do
    it 'syncs the gateway state and returns the current QR code when not open' do
      allow(client).to receive(:connection_state).with(instance_name)
                                                  .and_return('instance' => { 'state' => 'connecting' })
      allow(client).to receive(:fetch_qr).with(instance_name).and_return('base64' => qr_base64)

      get "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/connection",
          headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        'state' => 'connecting',
        'phone_number' => nil,
        'qr_base64' => qr_base64
      )
      expect(linked_channel.reload.provider_connection).to include('state' => 'connecting')
      expect(linked_channel.provider_connection['last_seen_at']).to be_present
    end

    it 'syncs the phone number and omits the QR code when the instance is open' do
      allow(client).to receive(:connection_state).with(instance_name)
                                                  .and_return('instance' => { 'state' => 'open' })
      allow(client).to receive(:fetch_instances).and_return(
        [{ 'name' => instance_name, 'ownerJid' => '447546309637@s.whatsapp.net', 'profileName' => 'Support' }]
      )

      get "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/connection",
          headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        'state' => 'open',
        'phone_number' => '+447546309637',
        'qr_base64' => nil
      )
      expect(linked_channel.reload.phone_number).to eq('+447546309637')
      expect(linked_channel.provider_connection['phone_number']).to eq('+447546309637')
    end

    it 'returns 422 when the gateway connection state request fails' do
      allow(client).to receive(:connection_state).and_raise(Whatsapp::Gateway::ClientError, 'gateway unavailable')

      get "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/connection",
          headers: admin.create_new_auth_token

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => 'gateway unavailable')
    end
  end

  describe 'POST /api/v1/accounts/:account_id/whatsapp_linked_device_inboxes/:id/reconnect' do
    it 'restarts the gateway instance and returns a fresh QR code' do
      allow(client).to receive(:restart_instance).with(instance_name).and_return({})
      allow(client).to receive(:fetch_qr).with(instance_name).and_return('base64' => qr_base64)

      post "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/reconnect",
           headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        'state' => 'connecting',
        'phone_number' => nil,
        'qr_base64' => qr_base64
      )
      expect(client).to have_received(:restart_instance).with(instance_name)
    end
  end

  describe 'DELETE /api/v1/accounts/:account_id/whatsapp_linked_device_inboxes/:id/connection' do
    it 'logs out the gateway instance and marks the connection disconnected' do
      allow(client).to receive(:logout_instance).with(instance_name).and_return({})

      delete "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/connection",
             headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('state' => 'disconnected')
      expect(linked_channel.reload.provider_connection['state']).to eq('disconnected')
      expect(Inbox.exists?(inbox.id)).to be(true)
      expect(client).to have_received(:logout_instance).with(instance_name)
    end
  end

  describe 'inbox validation' do
    let(:cloud_channel) do
      create(
        :channel_whatsapp,
        account: account,
        provider: 'whatsapp_cloud',
        provider_config: { 'api_key' => 'test_key', 'phone_number_id' => '123', 'business_account_id' => '123' },
        sync_templates: false,
        validate_provider_config: false
      )
    end
    let(:cloud_inbox) { cloud_channel.inbox }

    it 'returns not found for member actions on a non linked device inbox' do
      base_path = "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{cloud_inbox.id}"

      get "#{base_path}/connection", headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      post "#{base_path}/reconnect", headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      delete "#{base_path}/connection", headers: admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
    end

    it 'returns not found for a linked device inbox from another account' do
      other_account = create(:account)
      other_channel = create(
        :channel_whatsapp,
        account: other_account,
        provider: 'linked_device',
        phone_number: nil,
        provider_config: { 'webhook_secret' => 'other-secret' },
        provider_connection: { 'gateway_instance' => 'other-instance', 'state' => 'connecting' },
        sync_templates: false,
        validate_provider_config: false
      )

      get "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{other_channel.inbox.id}/connection",
          headers: admin.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'authorization' do
    it 'rejects an agent creating an inbox' do
      expect do
        post "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes",
             params: { name: 'Support' },
             headers: agent.create_new_auth_token,
             as: :json
      end.not_to change(Inbox, :count)

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects an agent reading the connection' do
      get "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/connection",
          headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects an agent reconnecting the inbox' do
      post "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/reconnect",
           headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects an agent disconnecting the inbox' do
      delete "/api/v1/accounts/#{account.id}/whatsapp_linked_device_inboxes/#{inbox.id}/connection",
             headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
