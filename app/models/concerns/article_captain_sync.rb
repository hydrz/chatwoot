module ArticleCaptainSync
  extend ActiveSupport::Concern

  included do
    after_commit :sync_captain_article, on: [:create, :update]
    after_destroy_commit :delete_captain_article
  end

  # Fork-local binding: Assistant.config['help_center_portal_ids'] lists portals whose
  # published articles are synced into that assistant's Captain documents.
  def captain_public_url
    root = portal&.help_center_url.to_s
    return "article:#{id}" if root.blank? || portal.slug.blank? || slug.blank?

    "#{root}/hc/#{portal.slug}/articles/#{slug}"
  end

  private

  def sync_captain_article
    return unless captain_article_changed?

    Captain::ArticleSyncJob.perform_later(id)
  end

  def delete_captain_article
    Captain::ArticleSyncJob.perform_later(id)
  end

  def captain_article_changed?
    return true if published? && captain_published_fields_changed?

    saved_change_to_status? && status_before_last_save == 'published' && !published?
  end

  def captain_published_fields_changed?
    previously_new_record? || saved_change_to_status? || saved_change_to_title? ||
      saved_change_to_content? || saved_change_to_slug? || saved_change_to_portal_id?
  end
end
