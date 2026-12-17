require 'pdf/reader'
require 'stringio'

class Captain::Documents::PdfTextExtractionService
  MAX_CONTENT_LENGTH = 200_000

  def initialize(input)
    @input = normalize_input(input)
  end

  def perform
    @input.rewind if @input.respond_to?(:rewind)
    reader = PDF::Reader.new(@input)
    pages = reader.pages
    content = pages.map { |page| page.text.to_s }.join("\n").truncate(MAX_CONTENT_LENGTH)
    { content: content, page_count: pages.size }
  end

  private

  def normalize_input(input)
    return StringIO.new(input) if input.is_a?(String) && input.start_with?('%PDF')

    input
  end
end
