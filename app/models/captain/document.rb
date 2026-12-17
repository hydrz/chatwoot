class Captain::Document < ApplicationRecord
  self.table_name = 'captain_documents'

  MAX_CONTENT_LENGTH = 200_000
  MAX_PDF_SIZE = 10.megabytes
  PDF_PREFIX = 'PDF:'.freeze
  MARKDOWN_PREFIX = 'MARKDOWN:'.freeze

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant'
  has_many :assistant_responses, as: :documentable, dependent: :destroy

  has_one_attached :pdf_file
  has_one_attached :markdown_file

  attr_accessor :markdown_content, :skip_processing

  enum :status, { in_progress: 0, available: 1 }
  enum :sync_status, { syncing: 0, synced: 1, failed: 2 }

  validates :external_link, presence: true
  validates :content, length: { maximum: MAX_CONTENT_LENGTH }
  validate :external_link_unique_per_assistant
  validate :assistant_belongs_to_account
  validate :validate_attachments
  validate :validate_markdown_content, if: :markdown_document?

  before_validation :assign_markdown_content
  before_validation :prepare_source_fields
  before_save :store_content_fingerprint

  after_create_commit :increment_account_document_usage
  after_create_commit :dispatch_processing

  scope :ordered, -> { order(created_at: :desc, id: :desc) }
  scope :matching, lambda { |term|
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(term.to_s.downcase)}%"
    where(arel_table[:name].lower.matches(pattern).or(arel_table[:content].lower.matches(pattern)))
  }

  def pdf?
    pdf_file.attached? || external_link.to_s.start_with?(PDF_PREFIX)
  end

  def web?
    !pdf? && external_link.to_s.match?(%r{\Ahttps?://}i)
  end

  def markdown?
    markdown_file.attached? || external_link.to_s.start_with?(MARKDOWN_PREFIX)
  end

  def content_fingerprint
    metadata&.dig('content_fingerprint') || Digest::SHA256.hexdigest(content.to_s)
  end

  def fingerprint_changed?(new_content)
    content_fingerprint != Digest::SHA256.hexdigest(new_content.to_s)
  end

  def merge_metadata!(values)
    update!(metadata: (metadata || {}).merge(values))
  end

  def record_sync_error!(code, message)
    merge_metadata!('last_sync_error_code' => code.to_s, 'last_sync_error' => message.to_s)
  end

  def clear_sync_error!
    return unless metadata&.key?('last_sync_error_code') || metadata&.key?('last_sync_error')

    update!(metadata: metadata.except('last_sync_error_code', 'last_sync_error'))
  end

  private

  def assign_markdown_content
    return if markdown_content.blank?

    self.content = markdown_content.to_s
    self.status = :available unless pdf_file.attached? || markdown_file.attached?
  end

  def prepare_source_fields
    if pdf_file.attached?
      prepare_pdf_source
    elsif markdown_file.attached? || markdown_content.present?
      prepare_markdown_source
    end
    self.name = fallback_name if name.blank?
  end

  def prepare_pdf_source
    base = File.basename(pdf_file.filename.to_s, '.*')
    self.external_link = "#{PDF_PREFIX} #{base}_#{timestamp}.pdf" if external_link.blank?
    self.name = base if name.blank?
  end

  def prepare_markdown_source
    self.content = read_markdown_file if markdown_file.attached? && content.blank?
    self.external_link = "#{MARKDOWN_PREFIX} #{markdown_base}_#{markdown_token}.md" if external_link.blank?
    assign_markdown_name
  end

  def assign_markdown_name
    self.name = markdown_base if name.blank? || markdown_content.present?
  end

  def markdown_base
    File.basename(markdown_filename, '.*').presence || 'markdown'
  end

  def markdown_filename
    markdown_file.attached? ? markdown_file.filename.to_s : name.presence || 'markdown.md'
  end

  def read_markdown_file
    markdown_file.download.to_s.force_encoding('UTF-8').scrub.truncate(MAX_CONTENT_LENGTH)
  rescue StandardError
    nil
  end

  def markdown_token
    SecureRandom.hex(4)
  end

  def timestamp
    Time.current.strftime('%Y%m%d%H%M%S')
  end

  def fallback_name
    return File.basename(pdf_file.filename.to_s, '.*') if pdf_file.attached?
    return File.basename(markdown_file.filename.to_s, '.*') if markdown_file.attached?

    external_link.to_s
  end

  def external_link_unique_per_assistant
    return if external_link.blank? || assistant_id.blank?

    scope = self.class.where(assistant_id: assistant_id, external_link: external_link)
    scope = scope.where.not(id: id) if persisted?
    errors.add(:external_link, :taken) if scope.exists?
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end

  def validate_attachments
    errors.add(:base, I18n.t('captain.multiple_files_error')) if pdf_file.attached? && markdown_file.attached?
    validate_pdf_attachment if pdf_file.attached?
  end

  def validate_pdf_attachment
    errors.add(:pdf_file, I18n.t('captain.pdf_format_error')) unless pdf_file.blob&.content_type == 'application/pdf'
    errors.add(:pdf_file, I18n.t('captain.pdf_size_error')) if pdf_file.blob&.byte_size.to_i > MAX_PDF_SIZE
  end

  def validate_markdown_content
    return if markdown_file.attached?

    errors.add(:content, :blank) if content.blank?
  end

  def markdown_document?
    markdown_file.attached? || markdown_content.present? || external_link.to_s.start_with?(MARKDOWN_PREFIX)
  end

  def store_content_fingerprint
    return if content.blank?

    fingerprint = Digest::SHA256.hexdigest(content)
    return if metadata&.dig('content_fingerprint') == fingerprint

    self.metadata = (metadata || {}).merge('content_fingerprint' => fingerprint)
  end

  def increment_account_document_usage
    account.increment_captain_document_usage
  end

  def dispatch_processing
    return if skip_processing

    if web?
      Captain::Documents::CrawlJob.perform_later(self)
    elsif file_document?
      Captain::Documents::ParserJob.perform_later(self)
    elsif markdown_text_document?
      Captain::Documents::ResponseBuilderJob.perform_later(self)
    end
  end

  def file_document?
    pdf_file.attached? || markdown_file.attached?
  end

  def markdown_text_document?
    markdown_content.present? || (markdown? && content.present?)
  end
end
