require 'nokogiri'
require 'reverse_markdown'

class Captain::Documents::HtmlToMarkdownService
  def initialize(html, max_length: nil)
    @html = html.to_s
    @max_length = max_length
  end

  def perform
    document = Nokogiri::HTML(@html)
    document.css('script, style, nav, footer, header, aside').remove
    body = document.at('body') || document
    markdown = ReverseMarkdown.convert(body.to_s).to_s.strip
    @max_length ? markdown[0, @max_length] : markdown
  end
end
