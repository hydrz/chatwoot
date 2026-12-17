class Captain::ArticleSyncService
  def initialize(article_or_id = nil, article: nil, article_id: nil)
    source = article_or_id || article || article_id
    @article_id = source.is_a?(Article) ? source.id : source
  end

  def perform
    article = Article.find_by(id: @article_id)
    if article&.published?
      sync_article(article)
    else
      delete_article_documents(article)
    end
  end

  private

  def sync_article(article)
    bound_assistants(article).each do |assistant|
      document = upsert_document(article, assistant)
      Captain::Documents::ResponseBuilderService.new(document).perform
    end
  end

  def bound_assistants(article)
    article.account.captain_assistants.find_each.select do |assistant|
      assistant.help_center_portal_ids.include?(article.portal_id)
    end
  end

  def upsert_document(article, assistant)
    document = find_document(article, assistant) || Captain::Document.new(account: article.account, assistant: assistant)
    document.skip_processing = true
    document.assign_attributes(
      name: article.title,
      external_link: article.captain_public_url,
      content: markdown_content(article),
      status: :available,
      sync_status: :synced,
      last_synced_at: Time.current,
      last_sync_attempted_at: Time.current,
      metadata: (document.metadata || {}).merge(
        'source' => 'help_center_article',
        'article_id' => article.id,
        'portal_id' => article.portal_id
      )
    )
    document.save!
    document
  end

  def find_document(article, assistant)
    document = documents_for_article(article.id).find_by(account_id: article.account_id, assistant_id: assistant.id)
    document || assistant.documents.find_by(external_link: article.captain_public_url)
  end

  def markdown_content(article)
    Captain::Documents::HtmlToMarkdownService.new(
      article.content,
      max_length: Captain::Document::MAX_CONTENT_LENGTH
    ).perform
  end

  def delete_article_documents(article)
    scope = documents_for_article(@article_id)
    scope = scope.where(account_id: article.account_id) if article
    scope.find_each(&:destroy!)
  end

  def documents_for_article(article_id)
    table = Captain::Document.arel_table
    metadata_article_id = Arel::Nodes::InfixOperation.new(
      '->>', table[:metadata], Arel::Nodes.build_quoted('article_id')
    )
    Captain::Document.where(metadata_article_id.eq(article_id.to_s))
  end
end
