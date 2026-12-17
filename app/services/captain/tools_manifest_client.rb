require 'json'

class Captain::ToolsManifestClient
  class Error < StandardError; end

  TIMEOUT = 10
  GITHUB_API = 'https://api.github.com'.freeze
  RAW_GITHUB = 'https://raw.githubusercontent.com'.freeze
  SOURCE_PATTERN = %r{\A([^/\s]+)/([^/\s]+)/(.+)\z}

  attr_reader :source, :owner, :repository, :folder

  def initialize(source:)
    @source = source.to_s
    match = SOURCE_PATTERN.match(@source)
    raise Error, I18n.t('captain.tools_manifest.invalid_source') unless match

    @owner = match[1]
    @repository = match[2]
    @folder = match[3].delete_prefix('/').delete_suffix('/')
  end

  def latest_revision
    return @latest_revision if defined?(@latest_revision)

    @latest_revision = fetch_latest_revision
  end

  def manifest(revision: nil)
    revision ||= latest_revision
    response = get_json(raw_manifest_url(revision))
    response.is_a?(Hash) ? response : {}
  end

  private

  def fetch_latest_revision
    path = ERB::Util.url_encode(folder)
    response = get_json("#{GITHUB_API}/repos/#{owner}/#{repository}/commits?path=#{path}&per_page=1")
    return response.first['sha'].to_s if response.is_a?(Array) && response.first.is_a?(Hash) && response.first['sha'].present?

    'main'
  end

  def raw_manifest_url(revision)
    "#{RAW_GITHUB}/#{owner}/#{repository}/#{revision}/#{folder}/manifest.json"
  end

  def get_json(url)
    response = HTTParty.get(url, headers: github_headers, timeout: TIMEOUT)
    raise Error, "Could not load the toolset manifest: HTTP #{response.code}" unless response.success?

    JSON.parse(response.body.to_s)
  rescue JSON::ParserError => e
    raise Error, "Invalid toolset manifest: #{e.message}"
  rescue HTTParty::Error, Net::OpenTimeout, Net::ReadTimeout, ::Timeout::Error, SocketError => e
    raise Error, "Could not load the toolset manifest: #{e.message}"
  end

  def github_headers
    headers = { 'Accept' => 'application/vnd.github+json', 'User-Agent' => 'ChatwootCaptainTools/1.0' }
    token = InstallationConfig.find_by(name: 'CAPTAIN_TOOLS_GITHUB_TOKEN')&.value.presence
    headers['Authorization'] = "Bearer #{token}" if token.present?
    headers
  end
end
