require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::Documents', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  def create_document(**attrs)
    defaults = { assistant: assistant, account: account, skip_processing: true }
    create(:captain_document, **defaults.merge(attrs))
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/documents' do
    let!(:web_document) do
      create_document(external_link: 'https://example.com/alpha', name: 'Alpha guide', content: 'How to reset password',
                      sync_status: :synced, last_synced_at: 1.hour.ago)
    end
    let!(:stale_document) do
      create_document(external_link: 'https://example.com/beta', name: 'Beta old', content: 'Other content',
                      sync_status: :synced, last_synced_at: 8.days.ago)
    end
    let!(:syncing_document) do
      create_document(external_link: 'https://example.com/gamma', name: 'Gamma', content: 'Syncing content',
                      sync_status: :syncing, last_synced_at: 1.day.ago)
    end
    let!(:failed_document) do
      create_document(external_link: 'https://example.com/delta', name: 'Delta', content: 'Failed content',
                      sync_status: :failed, last_synced_at: 1.day.ago)
    end
    let!(:pdf_document) do
      create_document(external_link: 'PDF: manual_20240101000000.pdf', name: 'Manual', content: 'PDF content',
                      status: :available)
    end

    it 'returns a paginated envelope for an account member' do
      get "/api/v1/accounts/#{account.id}/captain/documents",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:meta]).to eq(total_count: 5, page: 1)
      expect(json_response[:payload].first).to include(
        :id, :name, :external_link, :status, :sync_status, :assistant, :responses_count,
        :pdf_document, :markdown_document, :syncable, :content
      )
    end

    it 'filters by source web and pdf' do
      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { source: 'web' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |doc| doc[:id] }).to contain_exactly(
        web_document.id, stale_document.id, syncing_document.id, failed_document.id
      )

      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { source: 'pdf' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |doc| doc[:id] }).to eq([pdf_document.id])
    end

    it 'filters by sync status including stale documents' do
      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { filter: 'stale' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |doc| doc[:id] }).to eq([stale_document.id])

      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { filter: 'failed' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |doc| doc[:id] }).to eq([failed_document.id])

      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { filter: 'syncing' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |doc| doc[:id] }).to eq([syncing_document.id])
    end

    it 'filters by assistant, search_key, and sorts by name' do
      other_assistant = create(:captain_assistant, account: account)
      create_document(assistant: other_assistant, external_link: 'https://example.com/other', name: 'Other')

      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { assistant_id: assistant.id, search_key: 'password', sort: 'name' },
          headers: agent.create_new_auth_token, as: :json

      expect(json_response[:meta][:total_count]).to eq(1)
      expect(json_response[:payload].first[:id]).to eq(web_document.id)

      get "/api/v1/accounts/#{account.id}/captain/documents",
          params: { search_key: 'beta' }, headers: agent.create_new_auth_token, as: :json
      expect(json_response[:payload].map { |doc| doc[:id] }).to eq([stale_document.id])
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/documents/{id}' do
    it 'returns the document with content, metadata, and attachment URLs' do
      document = build(:captain_document, assistant: assistant, account: account, external_link: nil, name: nil,
                                          content: nil, skip_processing: true)
      document.pdf_file.attach(io: File.open(Rails.root.join('spec/assets/sample.pdf'), 'rb'),
                               filename: 'sample.pdf', content_type: 'application/pdf')
      document.save!

      get "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:pdf_document]).to be(true)
      expect(json_response[:pdf_file_url]).to be_present
      expect(json_response[:metadata]).to be_a(Hash)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/documents' do
    it 'creates a URL document and enqueues crawling' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/documents",
             params: { document: { assistant_id: assistant.id, name: 'Docs', external_link: 'https://example.com/docs' } },
             headers: admin.create_new_auth_token, as: :json
      end.to change(Captain::Document, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_response).to include(name: 'Docs', external_link: 'https://example.com/docs', status: 'in_progress')
      expect(Captain::Documents::CrawlJob).to have_been_enqueued
    end

    it 'creates a PDF document from multipart upload' do
      file = fixture_file_upload(Rails.root.join('spec/assets/sample.pdf'), 'application/pdf')

      expect do
        post "/api/v1/accounts/#{account.id}/captain/documents",
             params: { document: { assistant_id: assistant.id, pdf_file: file } },
             headers: admin.create_new_auth_token
      end.to change(Captain::Document, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_response[:pdf_document]).to be(true)
      expect(json_response[:external_link]).to match(/\APDF: sample_\d{14}\.pdf\z/)
      expect(json_response[:name]).to eq('sample')
      expect(json_response[:status]).to eq('in_progress')
      expect(Captain::Documents::ParserJob).to have_been_enqueued
    end

    it 'creates an available markdown document and generates FAQs' do
      fake_chat = FakeLlmChat.new
      fake_chat.reply_content = [{ question: 'Markdown question?', answer: 'Markdown answer' }].to_json
      allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
      embedding_service = instance_double(Captain::Llm::EmbeddingService, call: Array.new(1536, 0.1))
      allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)

      post "/api/v1/accounts/#{account.id}/captain/documents",
           params: { document: { assistant_id: assistant.id, name: 'notes.md', markdown_content: '# Notes' } },
           headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:status]).to eq('available')
      expect(json_response[:markdown_document]).to be(true)
      expect(json_response[:content]).to eq('# Notes')
      document = Captain::Document.find(json_response[:id])
      expect(Captain::Documents::ResponseBuilderJob).to have_been_enqueued.with(document)

      perform_enqueued_jobs(only: Captain::Documents::ResponseBuilderJob)
      perform_enqueued_jobs(only: Captain::Llm::UpdateEmbeddingJob)

      response_record = document.reload.assistant_responses.first
      expect(response_record.question).to eq('Markdown question?')
      expect(response_record.embedding).to be_present
    end

    it 'returns unprocessable entity for invalid documents and foreign assistants' do
      post "/api/v1/accounts/#{account.id}/captain/documents",
           params: { document: { assistant_id: assistant.id, external_link: '' } },
           headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)

      foreign_assistant = create(:captain_assistant)
      post "/api/v1/accounts/#{account.id}/captain/documents",
           params: { document: { assistant_id: foreign_assistant.id, external_link: 'https://example.com/docs' } },
           headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'forbids agents from creating documents' do
      expect do
        post "/api/v1/accounts/#{account.id}/captain/documents",
             params: { document: { assistant_id: assistant.id, external_link: 'https://example.com/docs' } },
             headers: agent.create_new_auth_token, as: :json
      end.not_to change(Captain::Document, :count)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/captain/documents/{id}/sync' do
    it 'queues a sync for a web document' do
      document = create_document(external_link: 'https://example.com/sync', sync_status: :synced)

      post "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}/sync",
           headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response[:sync_status]).to eq('syncing')
      expect(Captain::Documents::PerformSyncJob).to have_been_enqueued.with(document)
    end

    it 'returns unprocessable entity for non-web documents' do
      document = create_document(external_link: 'PDF: manual_20240101000000.pdf', status: :available)

      post "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}/sync",
           headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(Captain::Documents::PerformSyncJob).not_to have_been_enqueued
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/captain/documents/{id}' do
    it 'deletes the document and its generated responses' do
      document = create_document
      create(:captain_assistant_response, assistant: assistant, account: account, documentable: document)

      expect do
        delete "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}",
               headers: admin.create_new_auth_token, as: :json
      end.to change(Captain::Document, :count).by(-1)
        .and change(Captain::AssistantResponse, :count).by(-1)

      expect(response).to have_http_status(:no_content)
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/captain/documents/{id}/drilldown' do
    it 'returns the empty pagination envelope expected by the frontend' do
      document = create_document

      get "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}/drilldown",
          params: { page: 2 }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response).to eq(
        payload: [],
        meta: { current_page: 2, total_count: 0, conversation_count: 0 }
      )
    end
  end
end
