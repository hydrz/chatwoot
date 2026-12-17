require 'nokogiri'
require 'reverse_markdown'

class Captain::Documents::SimplePageCrawlService
  include Captain::Documents::UrlSafety

  CrawlError = Captain::Documents::UrlSafety::CrawlError
  MAX_PAGES = 25
  MAX_CONTENT_LENGTH = 15_000

  def self.normalize_url(url)
    Captain::Documents::UrlSafety.normalize_url(url)
  end

  def initialize(start_url)
    @start_url = start_url.to_s
    @start_uri = parse_safe_uri(@start_url)
    @host = @start_uri.host.to_s.downcase
  end

  def perform
    root_page, root_html = fetch_page(@start_url, required: true)
    links = sitemap_urls
    links = extract_links(root_html, @start_url) if links.empty?
    pages = [root_page]
    remaining_urls(links).first(MAX_PAGES - 1).each do |url|
      page = crawl_page(url)
      pages << page if page
    end
    pages
  end

  def fetch_single_page(url)
    page, = fetch_page(url, required: true)
    page
  end

  private

  def remaining_urls(links)
    root_link = self.class.normalize_url(@start_url)
    links.filter_map do |url|
      normalized = self.class.normalize_url(url)
      normalized if normalized != root_link
    end.uniq
  end

  def crawl_page(url)
    page, = fetch_page(url)
    page
  end

  def fetch_page(url, required: false)
    response = safe_get(url)
    return page_from_response(url, response) if response.success?

    raise CrawlError.new("HTTP #{response.code}", status_error_code(response.code)) if required

    nil
  rescue CrawlError
    raise if required

    nil
  rescue StandardError => e
    raise CrawlError.new(e.message, exception_error_code(e)) if required

    nil
  end

  def page_from_response(url, response)
    page = build_page(url, response.body.to_s)
    raise CrawlError.new('Page returned empty content', :content_empty) if page[:content].blank?

    [page, response.body.to_s]
  end

  def sitemap_urls
    sitemap_uri = @start_uri.dup
    sitemap_uri.path = '/sitemap.xml'
    sitemap_uri.query = nil
    sitemap_uri.fragment = nil
    xml = fetch_xml(sitemap_uri.to_s)
    return [] if xml.blank?

    document = Nokogiri::XML(xml)
    root = document.root
    return [] if root.nil?

    locs = locs_from(document)
    locs = locs.flat_map { |loc| nested_sitemap_locs(loc) } if root.name.casecmp('sitemapindex').zero?
    locs.filter_map { |loc| safe_same_host_url(loc, @start_uri.to_s) }.uniq
  rescue Nokogiri::XML::SyntaxError
    []
  end

  def nested_sitemap_locs(url)
    safe_url = safe_same_host_url(url, @start_uri.to_s)
    return [] unless safe_url

    xml = fetch_xml(safe_url)
    return [] if xml.blank?

    locs_from(Nokogiri::XML(xml))
  rescue Nokogiri::XML::SyntaxError
    []
  end

  def locs_from(document)
    document.xpath('//*[local-name()="loc"]').filter_map do |node|
      text = node.text.to_s.strip
      text if text.present?
    end
  end

  def fetch_xml(url)
    response = safe_get(url)
    response.body.to_s if response.success?
  rescue StandardError
    nil
  end

  def extract_links(html, base_url)
    Nokogiri::HTML(html.to_s).css('a[href]').filter_map do |node|
      safe_same_host_url(node['href'], base_url)
    end.uniq
  rescue StandardError
    []
  end

  def safe_same_host_url(href, base_url)
    url = self.class.normalize_url(URI.join(base_url, href.to_s))
    uri = parse_safe_uri(url)
    return nil unless uri.host.to_s.downcase == @host

    validate_public_url!(uri)
    self.class.normalize_url(uri)
  rescue CrawlError, URI::Error, ArgumentError
    nil
  end

  def build_page(url, html)
    document = Nokogiri::HTML(html)
    title = page_title(document)
    document.css('script, style, nav, footer, header, aside').remove
    body = document.at('body') || document
    markdown = ReverseMarkdown.convert(body.to_s).to_s.strip[0, MAX_CONTENT_LENGTH]
    { external_link: self.class.normalize_url(url), name: title.presence || default_title(url), content: markdown }
  end

  def page_title(document)
    document.at_css('title')&.text&.strip.presence || document.at_css('h1')&.text&.strip.presence
  end

  def default_title(url)
    URI.parse(url.to_s).host.to_s
  rescue URI::InvalidURIError
    url.to_s
  end

  def status_error_code(code)
    case code.to_i
    when 401, 403 then 'access_denied'
    when 404, 410 then 'not_found'
    when 408, 504 then 'timeout'
    else 'fetch_failed'
    end
  end

  def exception_error_code(error)
    return 'timeout' if timeout_error?(error)

    'fetch_failed'
  end

  def timeout_error?(error)
    error.is_a?(Timeout::Error) || error.is_a?(Net::OpenTimeout) || error.is_a?(Net::ReadTimeout)
  end
end
