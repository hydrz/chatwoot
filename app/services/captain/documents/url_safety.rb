require 'httparty'
require 'ipaddr'
require 'net/http'
require 'resolv'

module Captain::Documents::UrlSafety
  MAX_REDIRECTS = 3
  REQUEST_TIMEOUT = 10
  REDIRECT_CODES = [301, 302, 303, 307, 308].freeze
  USER_AGENT = 'ChatwootCaptainCrawler/1.0'.freeze
  PRIVATE_RANGES = [
    IPAddr.new('0.0.0.0/8'), IPAddr.new('10.0.0.0/8'), IPAddr.new('100.64.0.0/10'),
    IPAddr.new('127.0.0.0/8'), IPAddr.new('169.254.0.0/16'), IPAddr.new('172.16.0.0/12'),
    IPAddr.new('192.168.0.0/16'), IPAddr.new('::1/128'), IPAddr.new('fc00::/7'),
    IPAddr.new('fe80::/10')
  ].freeze

  class CrawlError < StandardError
    attr_reader :code

    def initialize(message, code = :fetch_failed)
      super(message)
      @code = code.to_s
    end
  end

  def self.normalize_url(url)
    uri = URI.parse(url.to_s).dup
    uri.fragment = nil
    uri.path = '/' if uri.path.blank?
    uri.to_s
  rescue URI::InvalidURIError
    url.to_s
  end

  private

  def safe_get(url)
    current = parse_safe_uri(url)
    redirects = 0
    loop do
      validate_public_url!(current)
      response = HTTParty.get(
        current.to_s,
        timeout: REQUEST_TIMEOUT,
        follow_redirects: false,
        headers: { 'User-Agent' => USER_AGENT }
      )
      return response unless REDIRECT_CODES.include?(response.code.to_i)

      redirects += 1
      raise CrawlError.new('Too many redirects', :fetch_failed) if redirects > MAX_REDIRECTS

      current = parse_safe_uri(URI.join(current.to_s, response.headers['location'].to_s).to_s)
    end
  end

  def parse_safe_uri(url)
    uri = URI.parse(url.to_s)
    raise CrawlError.new('Only HTTP and HTTPS URLs are supported', :fetch_failed) unless %w[http https].include?(uri.scheme&.downcase)
    raise CrawlError.new('URL must include a host', :fetch_failed) if uri.host.blank?
    raise CrawlError.new('URL credentials are not allowed', :fetch_failed) if uri.userinfo.present?

    uri
  rescue URI::InvalidURIError => e
    raise CrawlError.new(e.message, :fetch_failed)
  end

  def validate_public_url!(uri)
    resolved_addresses(uri.host).each do |address|
      ip = IPAddr.new(address)
      raise CrawlError.new('Private network URLs are not allowed', :fetch_failed) if private_ip?(ip)
    rescue IPAddr::InvalidAddressError
      next
    end
  end

  def resolved_addresses(host)
    literal = host.to_s.delete_prefix('[').delete_suffix(']')
    [IPAddr.new(literal).to_s]
  rescue IPAddr::InvalidAddressError
    resolve_host(host)
  end

  def resolve_host(host)
    Resolv.getaddresses(host)
  rescue StandardError
    []
  end

  def private_ip?(ip)
    PRIVATE_RANGES.any? { |range| range.include?(ip) }
  end
end
