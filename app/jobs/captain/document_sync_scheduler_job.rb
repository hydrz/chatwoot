class Captain::DocumentSyncSchedulerJob < ApplicationJob
  queue_as :scheduled_jobs
  MAX_DOCUMENTS_PER_RUN = 200
  STALE_AFTER = 24.hours

  def perform
    due_documents.to_a.each do |document|
      Captain::Documents::PerformSyncJob.perform_later(document)
    end
  end

  private

  def due_documents
    relation = Captain::Document.available.synced
                                .where(Captain::Document.arel_table[:updated_at].lt(STALE_AFTER.ago))
                                .where(url_condition)
                                .where(not_prefixed('pdf:'))
                                .where(not_prefixed('article:'))
    relation.order(:updated_at, :id).limit(MAX_DOCUMENTS_PER_RUN)
  end

  def url_condition
    link = Captain::Document.arel_table[:external_link].lower
    link.matches('http://%').or(link.matches('https://%'))
  end

  def not_prefixed(prefix)
    link = Captain::Document.arel_table[:external_link].lower
    link.does_not_match("#{prefix}%")
  end
end
