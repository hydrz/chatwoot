require 'rails_helper'

RSpec.describe 'Super Admin WhatsApp gateway', type: :request do
  let(:super_admin) { create(:super_admin) }
  let(:gateway_url) { 'http://gateway.test' }
  let(:api_key) { 'gateway-secret-key' }

  describe 'GET /super_admin/whatsapp_gateway' do
    context 'when it is an unauthenticated super admin' do
      it 'redirects to sign in' do
        get '/super_admin/whatsapp_gateway'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when it is an authenticated super admin' do
      before { sign_in(super_admin, scope: :super_admin) }

      it 'shows deployment guidance when the gateway is not configured' do
        with_modified_env(WHATSAPP_GATEWAY_URL: nil, WHATSAPP_GATEWAY_API_KEY: nil) do
          get '/super_admin/whatsapp_gateway'
        end

        expect(response).to have_http_status(:success)
        expect(response.body).to include('WHATSAPP_GATEWAY_URL')
        expect(response.body).to include('WHATSAPP_GATEWAY_API_KEY')
        expect(response.body).to include('WhatsApp gateway is powered by Evolution API (Apache License 2.0).')
      end

      it 'shows gateway health and instances when configured' do
        stub_request(:get, "#{gateway_url}/")
          .with(headers: { 'apikey' => api_key })
          .to_return(status: 200, body: { status: 'ok', version: '2.3.8' }.to_json,
                     headers: { 'Content-Type' => 'application/json' })
        stub_request(:get, "#{gateway_url}/instance/fetchInstances")
          .with(headers: { 'apikey' => api_key })
          .to_return(status: 200, body: [{ name: 'acct1-inbox2-abc123', connectionStatus: 'open',
                                           ownerJid: '447546309637@s.whatsapp.net', profileName: 'Support' }].to_json,
                     headers: { 'Content-Type' => 'application/json' })

        with_modified_env(WHATSAPP_GATEWAY_URL: gateway_url, WHATSAPP_GATEWAY_API_KEY: api_key) do
          get '/super_admin/whatsapp_gateway'
        end

        expect(response).to have_http_status(:success)
        expect(response.body).to include('2.3.8')
        expect(response.body).to include('acct1-inbox2-abc123')
        expect(response.body).to include('447546309637@s.whatsapp.net')
        expect(response.body).to include('Support')
        expect(response.body).to include('WhatsApp gateway is powered by Evolution API (Apache License 2.0).')
      end

      it 'renders an error state instead of failing when the gateway is unreachable' do
        stub_request(:get, "#{gateway_url}/").to_return(status: 503, body: 'unavailable')
        stub_request(:get, "#{gateway_url}/instance/fetchInstances").to_return(status: 503, body: 'unavailable')

        with_modified_env(WHATSAPP_GATEWAY_URL: gateway_url, WHATSAPP_GATEWAY_API_KEY: api_key) do
          get '/super_admin/whatsapp_gateway'
        end

        expect(response).to have_http_status(:success)
        expect(response.body).to include('Could not reach the WhatsApp gateway.')
      end
    end
  end
end
