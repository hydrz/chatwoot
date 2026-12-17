class Captain::Documents::PerformSyncJob < ApplicationJob
  queue_as :default

  def perform(document)
    @document = document
    mark_syncing
    root_document? ? sync_root : sync_single_page
    @document.clear_sync_error!
  rescue StandardError => e
    record_failure(e)
  end

  private

  def mark_syncing
    @document.update!(sync_status: :syncing, last_sync_attempted_at: Time.current)
  end

  def root_document?
    @document.metadata&.dig('crawl_root').blank?
  end

  def sync_root
    root_link = Captain::Documents::SimplePageCrawlService.normalize_url(@document.external_link)
    pages = Captain::Documents::SimplePageCrawlService.new(@document.external_link).perform
    sync_pages(root_link, pages)
  end

  def sync_pages(root_link, pages)
    now = Time.current
    existing = children_index(root_link)
    seen_links = []
    pages.each do |page|
      link = Captain::Documents::SimplePageCrawlService.normalize_url(page[:external_link])
      seen_links << link
      if link == root_link
        sync_document(@document, page, now)
      else
        sync_child(page, link, root_link, existing, now)
      end
    end
    remove_missing_children(existing, seen_links)
    @document.update!(sync_status: :synced, last_synced_at: now)
  end

  def sync_child(page, link, root_link, existing, now)
    child = existing[link]
    if child
      sync_document(child, page, now)
    else
      new_child = create_child(page, link, root_link, now)
      enqueue_builder(new_child)
    end
  end

  def children_index(root_link)
    documents = Captain::Document.where(assistant_id: @document.assistant_id, account_id: @document.account_id)
    documents = documents.where.not(id: @document.id)
    documents.find_each.each_with_object({}) do |document, index|
      next unless document.metadata&.dig('crawl_root') == root_link

      index[Captain::Documents::SimplePageCrawlService.normalize_url(document.external_link)] = document
    end
  end

  def sync_document(document, page, now)
    content = page[:content].to_s
    changed = document.fingerprint_changed?(content)
    attrs = {
      content: content,
      status: :available,
      sync_status: :synced,
      last_synced_at: now,
      last_sync_attempted_at: now
    }
    update_document(document, attrs, changed)
    enqueue_builder(document) if changed
  end

  def update_document(document, attrs, changed)
    if changed
      document.assign_attributes(attrs)
    else
      document.assign_attributes(attrs.except(:content))
    end
    document.save!
  end

  def sync_single_page
    page = Captain::Documents::SimplePageCrawlService.new(@document.external_link).fetch_single_page(@document.external_link)
    sync_document(@document, page, Time.current)
  end

  def create_child(page, link, root_link, now)
    child = Captain::Document.new(
      account: @document.account,
      assistant: @document.assistant,
      external_link: link,
      name: page[:name].presence || link,
      content: page[:content],
      status: :available,
      sync_status: :synced,
      last_synced_at: now,
      last_sync_attempted_at: now,
      metadata: { 'crawl_root' => root_link }
    )
    child.skip_processing = true
    child.save!
    child
  end

  def remove_missing_children(existing, seen_links)
    existing.each do |link, child|
      child.destroy! unless seen_links.include?(link)
    end
  end

  def enqueue_builder(document)
    Captain::Documents::ResponseBuilderJob.perform_later(document)
  end

  def record_failure(error)
    code = (error.respond_to?(:code) && error.code.presence) ? error.code : 'sync_error'
    @document.update!(
      sync_status: :failed,
      last_sync_attempted_at: Time.current,
      metadata: (@document.metadata || {}).merge('last_sync_error_code' => code.to_s, 'last_sync_error' => error.message.to_s)
    )
  rescue StandardError => e
    Rails.logger.error("Document sync failed for #{@document&.id}: #{e.message}")
  end
end
