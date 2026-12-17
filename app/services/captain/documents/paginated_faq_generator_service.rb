class Captain::Documents::PaginatedFaqGeneratorService
  CHUNK_SIZE = 6_000
  MAX_FAQS = 50
  PDF_FEATURE = 'pdf_faq_generation'.freeze

  def initialize(content:, account:)
    @content = content.to_s
    @account = account
  end

  def perform
    return [] if @content.blank?

    faqs = chunks.flat_map { |chunk| generate_chunk(chunk) }
    dedupe(faqs).first(MAX_FAQS)
  end

  private

  def generate_chunk(chunk)
    Captain::Documents::FaqGeneratorService.new(content: chunk, account: @account, feature: PDF_FEATURE).perform
  end

  def chunks
    @content.split(/\n{2,}/).each_with_object([]) do |paragraph, result|
      add_paragraph(paragraph, result)
    end
  end

  def add_paragraph(paragraph, chunks)
    return if paragraph.blank?

    if paragraph.length > CHUNK_SIZE
      paragraph.scan(/.{1,#{CHUNK_SIZE}}/mo).each { |slice| chunks << slice }
    elsif chunks.last && chunks.last.length + paragraph.length + 2 <= CHUNK_SIZE
      chunks[-1] = "#{chunks.last}\n\n#{paragraph}"
    else
      chunks << paragraph
    end
  end

  def dedupe(faqs)
    seen = {}
    faqs.each_with_object([]) do |faq, result|
      question = faq[:question]
      next if seen[question]

      seen[question] = true
      result << faq
    end
  end
end
