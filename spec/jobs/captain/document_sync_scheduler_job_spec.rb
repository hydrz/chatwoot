require 'rails_helper'

RSpec.describe Captain::DocumentSyncSchedulerJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }

  def create_document(external_link:, updated_at:, status: :available, sync_status: :synced)
    document = create(:captain_document, assistant: assistant, account: account, external_link: external_link,
                                         status: status, sync_status: sync_status, skip_processing: true)
    document.update_columns(updated_at: updated_at)
    document
  end

  it 'enqueues only stale URL documents that are available and synced' do
    due = create_document(external_link: 'https://example.com/docs', updated_at: 25.hours.ago)
    pdf = create_document(external_link: 'PDF: manual.pdf', updated_at: 25.hours.ago)
    article = create_document(external_link: 'article:42', updated_at: 25.hours.ago)
    fresh = create_document(external_link: 'https://example.com/fresh', updated_at: 23.hours.ago)
    in_progress = create_document(external_link: 'https://example.com/progress', updated_at: 25.hours.ago,
                                  status: :in_progress)
    syncing = create_document(external_link: 'https://example.com/syncing', updated_at: 25.hours.ago,
                              sync_status: :syncing)

    described_class.perform_now

    expect(Captain::Documents::PerformSyncJob).to have_been_enqueued.with(due)
    [pdf, article, fresh, in_progress, syncing].each do |document|
      expect(Captain::Documents::PerformSyncJob).not_to have_been_enqueued.with(document)
    end
  end

  it 'caps each run at 200 documents' do
    documents = Array.new(201) do |index|
      create_document(external_link: "https://example.com/docs/#{index}", updated_at: 25.hours.ago)
    end

    described_class.perform_now

    expect(Captain::Documents::PerformSyncJob).to have_been_enqueued.exactly(200).times
    expect(Captain::Documents::PerformSyncJob).not_to have_been_enqueued.with(documents.last)
  end
end
