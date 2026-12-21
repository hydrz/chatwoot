require 'rails_helper'

RSpec.describe Whatsapp::LinkedDevice::ChannelCreationService do
  let(:account) { create(:account) }
  let(:inbox_name) { 'Support' }
  let(:user) { create(:user, account: account, role: 'administrator') }
  let(:service) { described_class.new(account: account, name: inbox_name, user: user) }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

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
    stub_request(:post, 'http://gateway.test/instance/create')
      .to_return(status: 201, body: { instance: {} }.to_json, headers: json_headers)
    stub_request(:post, %r{\Ahttp://gateway.test/webhook/set/})
      .to_return(status: 200, body: {}.to_json, headers: json_headers)
  end

  describe '#perform' do
    it 'creates the linked device inbox with connecting connection state' do
      inbox = service.perform
      channel = inbox.channel

      expect(inbox).to be_persisted.and have_attributes(account: account, name: inbox_name)
      expect(InboxMember.exists?(inbox: inbox, user: user)).to be(true)
      expect(channel).to have_attributes(provider: 'linked_device', phone_number: nil)
      expect(channel.provider_config['webhook_secret']).to match(/\A[0-9a-f]{32}\z/)
      expect(channel.provider_connection).to include('state' => 'connecting')
      expect(channel.provider_connection['gateway_instance']).to match(/\Aacct#{account.id}-inbox#{inbox.id}-[a-z0-9]{6}\z/)
    end

    it 'calls the gateway contract with the instance name and webhook config' do
      inbox = service.perform
      channel = inbox.channel
      instance_name = channel.provider_connection['gateway_instance']

      expect(
        a_request(:post, 'http://gateway.test/instance/create')
          .with { |request| JSON.parse(request.body)['instanceName'] == instance_name }
      ).to have_been_made.once

      webhook_payload = nil
      expect(
        a_request(:post, "http://gateway.test/webhook/set/#{instance_name}").with do |request|
          webhook_payload = JSON.parse(request.body)
          true
        end
      ).to have_been_made.once

      expect(webhook_payload).to eq(
        'webhook' => {
          'enabled' => true,
          'url' => "http://rails.test/webhooks/whatsapp_linked_device/#{channel.provider_config['webhook_secret']}",
          'webhookByEvents' => false,
          'webhookBase64' => true,
          'events' => %w[MESSAGES_UPSERT MESSAGES_UPDATE CONNECTION_UPDATE]
        }
      )
    end

    it 'falls back to FRONTEND_URL for the webhook base URL' do
      with_modified_env(WHATSAPP_GATEWAY_WEBHOOK_BASE_URL: nil, FRONTEND_URL: 'http://fallback.test') do
        inbox = service.perform
        channel = inbox.channel

        expect(
          a_request(:post, %r{\Ahttp://gateway.test/webhook/set/}).with do |request|
            JSON.parse(request.body).dig('webhook', 'url') ==
              "http://fallback.test/webhooks/whatsapp_linked_device/#{channel.provider_config['webhook_secret']}"
          end
        ).to have_been_made.once
      end
    end

    it 'raises without creating records when the gateway is not configured' do
      with_modified_env(WHATSAPP_GATEWAY_URL: nil, WHATSAPP_GATEWAY_API_KEY: nil) do
        expect do
          expect { service.perform }.to raise_error(Whatsapp::Gateway::ClientError, 'not configured')
        end.not_to(change { [Inbox.count, Channel::Whatsapp.count] })
      end
    end

    it 'raises without creating records when no webhook base URL is configured' do
      with_modified_env(WHATSAPP_GATEWAY_WEBHOOK_BASE_URL: nil, FRONTEND_URL: nil) do
        expect do
          expect { service.perform }.to raise_error(ArgumentError, /WHATSAPP_GATEWAY_WEBHOOK_BASE_URL/)
        end.not_to(change { [Inbox.count, Channel::Whatsapp.count] })
      end
    end

    it 'destroys the inbox and channel when create_instance fails' do
      stub_request(:post, 'http://gateway.test/instance/create').to_return(status: 500, body: 'gateway error')

      expect do
        expect { service.perform }.to raise_error(Whatsapp::Gateway::ClientError)
      end.not_to(change { [Inbox.count, Channel::Whatsapp.count] })
    end

    it 'destroys the inbox and channel when set_webhook fails' do
      stub_request(:post, %r{\Ahttp://gateway.test/webhook/set/}).to_return(status: 500, body: 'gateway error')

      expect do
        expect { service.perform }.to raise_error(Whatsapp::Gateway::ClientError)
      end.not_to(change { [Inbox.count, Channel::Whatsapp.count] })
    end
  end
end
