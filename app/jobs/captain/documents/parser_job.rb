require 'stringio'

class Captain::Documents::ParserJob < ApplicationJob
  queue_as :default

  def perform(document)
    @document = document
    if document.pdf_file.attached?
      extract_pdf
    elsif document.markdown_file.attached?
      extract_markdown
    end
    Captain::Documents::ResponseBuilderJob.perform_later(@document)
  rescue StandardError => e
    record_failure(e)
  end

  private

  def extract_pdf
    input = StringIO.new(@document.pdf_file.download)
    result = Captain::Documents::PdfTextExtractionService.new(input).perform
    @document.update!(content: result[:content], status: :available)
  end

  def extract_markdown
    content = @document.markdown_file.download.to_s.force_encoding('UTF-8').scrub.truncate(Captain::Document::MAX_CONTENT_LENGTH)
    @document.update!(content: content, status: :available)
  end

  def record_failure(error)
    @document.record_sync_error!('processing_failed', error.message)
    Rails.logger.warn("Document #{@document.id} parsing failed: #{error.message}")
  rescue StandardError => e
    Rails.logger.error("Document parsing failed for #{@document&.id}: #{e.message}")
  end
end
