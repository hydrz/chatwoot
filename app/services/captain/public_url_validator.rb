require 'ipaddr'
require 'resolv'
require 'uri'

class Captain::PublicUrlValidator
  class InvalidUrlError < StandardError; end

  PRIVATE_RANGES = [
    IPAddr.new('0.0.0.0/8'), IPAddr.new('10.0.0.0/8'), IPAddr.new('100.64.0.0/10'),
    IPAddr.new('127.0.0.0/8'), IPAddr.new('169.254.0.0/16'), IPAddr.new('172.16.0.0/12'),
    IPAddr.new('192.168.0.0/16'), IPAddr.new('198.18.0.0/15'), IPAddr.new('224.0.0.0/4'),
    IPAddr.new('240.0.0.0/4'), IPAddr.new('::/128'), IPAddr.new('::1/128'),
    IPAddr.new('fc00::/7'), IPAddr.new('fe80::/10'), IPAddr.new('ff00::/8')
  ].freeze

  attr_reader :url

  def initialize(url)
    @url = url
  end

  def valid?
    self.class.valid?(@url)
  end

  def validate!
    self.class.validate!(@url)
  end

  def self.valid?(url)
    validate!(url)
    true
  rescue InvalidUrlError
    false
  end

  def self.public_url?(url)
    valid?(url)
  end

  def self.call(url)
    valid?(url)
  end

  def self.validate!(url)
    uri = parse_uri(url)
    resolved_addresses(uri.host).each do |address|
      raise InvalidUrlError, 'Private network URLs are not allowed' if private_address?(address)
    end
    true
  end

  def self.parse_uri(url)
    uri = URI.parse(url.to_s)
    raise InvalidUrlError, 'Only HTTP and HTTPS URLs are supported' unless %w[http https].include?(uri.scheme&.downcase)
    raise InvalidUrlError, 'URL must include a host' if uri.host.blank?
    raise InvalidUrlError, 'URL credentials are not allowed' if uri.userinfo.present?

    uri
  rescue URI::InvalidURIError => e
    raise InvalidUrlError, e.message
  end

  def self.resolved_addresses(host)
    literal = host.to_s.delete_prefix('[').delete_suffix(']')
    return [IPAddr.new(literal).to_s] if ip_literal?(literal)
    return ['127.0.0.1'] if literal.casecmp?('localhost')

    Resolv.getaddresses(host)
  rescue StandardError
    []
  end

  def self.ip_literal?(value)
    IPAddr.new(value)
    true
  rescue IPAddr::InvalidAddressError
    false
  end

  def self.private_address?(address)
    ip = IPAddr.new(address)
    return true if private_range?(ip)

    mapped = mapped_ipv4(ip)
    mapped.present? && private_range?(mapped)
  rescue IPAddr::InvalidAddressError
    false
  end

  def self.private_range?(ip)
    PRIVATE_RANGES.any? { |range| range.include?(ip) }
  end

  def self.mapped_ipv4(ip)
    ip.ipv4_mapped if ip.ipv6? && ip.respond_to?(:ipv4_mapped)
  end
end
