require 'base64'
require 'cgi'
require 'httparty'
require 'json'
require 'uri'

class Captain::CustomToolHttpExecutor
  class Error < StandardError; end

  TIMEOUT = 10
  MAX_REDIRECTS = 3
  RAW_BODY_LIMIT = 20_000
  REDIRECT_CODES = [301, 302, 303, 307, 308].freeze
  PLACEHOLDER_PATTERN = /\{\{\s*([\w.]+)\s*\}\}/.freeze

  def initialize(tool:, parameters: {})
    @tool = tool
    @parameters = normalize_parameters(parameters)
  end

  def perform
    response = request_with_redirects
    { status: response.code.to_i, body: response.body.to_s[0, RAW_BODY_LIMIT] }
  rescue Captain::PublicUrlValidator::InvalidUrlError => e
    raise Error, e.message
  rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED,
         OpenSSL::SSL::SSLError, HTTParty::Error => e
    raise Error, "Request failed: #{e.message}"
  end

  def render_response_template(body)
    template = @tool.response_template.to_s
    return body.to_s[0, RAW_BODY_LIMIT] if template.blank?

    parsed = parse_response_body(body)
    context = @parameters.merge('response' => parsed)
    render_template(template, context)
  end

  private

  def request_with_redirects
    uri = build_uri
    redirects = 0
    loop do
      Captain::PublicUrlValidator.validate!(uri.to_s)
      response = perform_request(uri)
      return response unless REDIRECT_CODES.include?(response.code.to_i) && response.headers['location'].present?

      redirects += 1
      raise Error, 'Too many redirects' if redirects > MAX_REDIRECTS

      uri = URI.join(uri.to_s, response.headers['location'].to_s)
    end
  end

  def perform_request(uri)
    method = @tool.http_method.to_s.upcase
    options = request_options(method)
    HTTParty.public_send(method.downcase.to_sym, uri.to_s, options)
  rescue NoMethodError
    raise Error, "Unsupported HTTP method: #{method}"
  end

  def request_options(method)
    headers = build_headers
    options = { headers: headers, timeout: TIMEOUT, follow_redirects: false }
    if @tool.request_template.present?
      options[:body] = render_template(@tool.request_template, @parameters)
      ensure_content_type!(headers)
    elsif method == 'GET'
      options[:query] = @parameters if @parameters.present?
    else
      options[:body] = @parameters.to_json
      ensure_content_type!(headers)
    end
    options
  end

  def build_uri
    url = @tool.endpoint_url.to_s.gsub(PLACEHOLDER_PATTERN) do
      CGI.escape(lookup_value(Regexp.last_match(1), @parameters).to_s).tr('+', '%20')
    end
    URI.parse(url)
  rescue URI::InvalidURIError => e
    raise Error, "Invalid endpoint URL: #{e.message}"
  end

  def build_headers
    headers = normalize_hash(@tool.headers)
    headers['Accept'] ||= 'application/json'
    headers['User-Agent'] ||= 'ChatwootCaptainCustomTool/1.0'
    auth_headers.each { |name, value| headers[name] = value }
    headers
  end

  def auth_headers
    config = normalize_hash(@tool.auth_config)
    case @tool.auth_type.to_s
    when 'bearer'
      { 'Authorization' => "Bearer #{config['token']}" }
    when 'basic'
      credentials = Base64.strict_encode64("#{config['username']}:#{config['password']}")
      { 'Authorization' => "Basic #{credentials}" }
    when 'api_key'
      header_name = config['name'].presence || 'X-API-Key'
      { header_name => config['key'].to_s }
    else
      {}
    end
  end

  def ensure_content_type!(headers)
    return if headers.keys.any? { |name| name.casecmp?('content-type') }

    headers['Content-Type'] = 'application/json'
  end

  def normalize_parameters(parameters)
    return {} if parameters.blank?

    normalize_hash(parameters)
  end

  def normalize_hash(value)
    return {} if value.nil?

    hash = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    hash.stringify_keys
  rescue StandardError
    {}
  end

  def parse_response_body(body)
    parsed = JSON.parse(body.to_s)
    parsed
  rescue JSON::ParserError
    body.to_s
  end

  def render_template(template, context)
    template.to_s.gsub(PLACEHOLDER_PATTERN) do
      lookup_value(Regexp.last_match(1), context).to_s
    end
  end

  def lookup_value(path, context)
    parts = path.split('.')
    if parts.first == 'response'
      return context['response'] if parts.length == 1

      dig_value(context['response'], parts[1..])
    else
      dig_value(context, parts)
    end
  end

  def dig_value(value, parts)
    parts.reduce(value) do |current, part|
      break nil if current.nil?

      if current.is_a?(Hash)
        current.key?(part) ? current[part] : current[part.to_sym]
      elsif current.is_a?(Array) && part.match?(/\A\d+\z/)
        current[part.to_i]
      end
    end
  end
end
