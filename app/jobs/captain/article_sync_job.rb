class Captain::ArticleSyncJob < ApplicationJob
  queue_as :default

  def perform(article_id)
    Captain::ArticleSyncService.new(article_id).perform
  rescue StandardError => e
    Rails.logger.error("Captain article sync failed for article #{article_id}: #{e.message}")
  end
end
