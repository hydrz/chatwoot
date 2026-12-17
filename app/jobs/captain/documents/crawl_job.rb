class Captain::Documents::CrawlJob < ApplicationJob
  queue_as :default

  def perform(document)
    @document = document
    root_link = Captain::Documents::SimplePageCrawlService.normalize_url(document.external_link)
    pages = Captain::Documents::SimplePageCrawlService.new(document.external_link).perform
    process_pages(root_link, pages)
  rescue StandardError => e
    record_failure(e)
  end

  private

  def process_pages(root_link, pages)
    root_page = pages.find { |page| normalized_link(page) == root_link } || pages.first
    update_root(root_page)
    enqueue_builder(@document)
    pages.each do |page|
      next if page.equal?(root_page) || normalized_link(page) == root_link

      child = upsert_child(page, root_link)
      enqueue_builder(child)
    end
    @document.clear_sync_error!
  end

  def normalized_link(page)
    Captain::Documents::SimplePageCrawlService.normalize_url(page[:external_link])
  end

  def update_root(page)
    @document.assign_attributes(
      content: page[:content],
      name: @document.name.presence || page[:name].presence,
      status: :available,
      sync_status: :synced,
      last_synced_at: Time.current,
      last_sync_attempted_at: Time.current
    )
    @document.save!
  end

  def upsert_child(page, root_link)
    link = normalized_link(page)
    child = find_child(link) || Captain::Document.new(
      account: @document.account,
      assistant: @document.assistant,
      external_link: link
    )
    child.skip_processing = true
    child.assign_attributes(
      name: page[:name].presence || child.name.presence || link,
      content: page[:content],
      status: :available,
      sync_status: :synced,
      last_synced_at: Time.current,
      last_sync_attempted_at: Time.current,
      metadata: (child.metadata || {}).merge('crawl_root' => root_link)
    )
    child.save!
    child
  end

  def find_child(link)
    Captain::Document.find_by(assistant_id: @document.assistant_id, account_id: @document.account_id, external_link: link)
  end

  def enqueue_builder(document)
    Captain::Documents::ResponseBuilderJob.perform_later(document)
  end

  def record_failure(error)
    code = (error.respond_to?(:code) && error.code.presence) ? error.code : 'sync_error'
    @document.record_sync_error!(code, error.message)
    @document.update!(sync_status: :failed, last_sync_attempted_at: Time.current)
  rescue StandardError => e
    Rails.logger.error("Document crawl failed for #{@document&.id}: #{e.message}")
  end
end
