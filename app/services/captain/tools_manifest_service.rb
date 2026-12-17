class Captain::ToolsManifestService
  class Error < StandardError; end

  attr_reader :source, :owner, :repository, :folder

  def self.installed_for(assistant)
    grouped = installed_tools_for(assistant).group_by do |tool|
      metadata = tool.source_metadata.to_h.stringify_keys
      [metadata['repository'], metadata['path'], metadata['version']]
    end
    grouped.map do |(repository, path, version), tools|
      {
        repository: repository,
        path: path,
        version: version,
        updated_at: tools.map(&:updated_at).max&.iso8601
      }
    end
  end

  def self.installed_tools_for(assistant)
    tools = assistant.custom_tools.where.not(source_metadata: nil).to_a
    tools.select { |tool| tool.source_metadata.to_h.stringify_keys['repository'].present? }
  end

  def initialize(source:)
    @client = Captain::ToolsManifestClient.new(source: source)
    @source = @client.source
    @owner = @client.owner
    @repository = @client.repository
    @folder = @client.folder
  rescue Captain::ToolsManifestClient::Error => e
    raise Error, e.message
  end

  def latest_revision
    @client.latest_revision
  rescue Captain::ToolsManifestClient::Error => e
    raise Error, e.message
  end

  def manifest(revision: nil)
    @client.manifest(revision: revision)
  rescue Captain::ToolsManifestClient::Error => e
    raise Error, e.message
  end

  def preview(assistant:, revision: nil)
    revision ||= latest_revision
    data = manifest(revision: revision)
    parser = Captain::ToolsManifestParser.new(data)
    preview_payload(assistant, data, parser, revision)
  rescue Captain::ToolsManifestClient::Error => e
    raise Error, e.message
  end

  def install(assistant:, revision:, configuration: {})
    revision ||= latest_revision
    raise Error, I18n.t('captain.tools_manifest.invalid_configuration') if revision.blank?

    data = manifest(revision: revision)
    parser = Captain::ToolsManifestParser.new(data)
    values = parser.configuration(configuration)
    installed_tools(assistant).each(&:destroy!)
    parser.tools.map { |definition| create_tool(assistant, definition, values, data, revision) }
  rescue Captain::ToolsManifestClient::Error => e
    raise Error, e.message
  end

  def uninstall(assistant:)
    installed_tools(assistant).each(&:destroy!)
  end

  private

  def preview_payload(assistant, data, parser, revision)
    installed_tools = installed_tools(assistant)
    installed_revision = installed_tools.filter_map { |tool| tool.source_metadata&.dig('revision') }.first
    tool_definitions = parser.tools
    preview_identity(data, revision).merge(
      preview_state(installed_tools, installed_revision, tool_definitions, revision)
    ).merge(fields: parser.fields, tools: preview_tools(tool_definitions))
  end

  def preview_identity(data, revision)
    {
      name: data['name'].presence || folder,
      description: data['description'].to_s,
      version: (data['version'].presence || '0.0.0').to_s,
      repository: repository_name,
      path: folder,
      revision: revision
    }
  end

  def preview_state(installed_tools, installed_revision, tool_definitions, revision)
    {
      installed_revision: installed_revision,
      up_to_date: installed_revision == revision && installed_tools.size >= tool_definitions.size
    }
  end

  def preview_tools(tool_definitions)
    tool_definitions.map do |tool|
      { id: tool[:slug], title: tool[:title], description: tool[:description], http_method: tool[:http_method] }
    end
  end

  def installed_tools(assistant)
    tools = assistant.custom_tools.where.not(source_metadata: nil).to_a
    tools.select do |tool|
      metadata = tool.source_metadata.to_h.stringify_keys
      metadata['repository'].to_s.casecmp?(repository_name) && metadata['path'].to_s == folder
    end
  end

  def repository_name
    "#{owner}/#{repository}".downcase
  end

  def create_tool(assistant, definition, values, manifest, revision)
    tool = assistant.custom_tools.new(tool_attributes(assistant, definition, values, manifest, revision))
    tool.save!
    tool
  end

  def tool_attributes(assistant, definition, values, manifest, revision)
    {
      account: assistant.account,
      slug: definition[:slug],
      title: definition[:title],
      description: definition[:description],
      endpoint_url: definition[:endpoint_url].presence || 'https://example.invalid/',
      http_method: definition[:http_method],
      request_template: definition[:request_template],
      response_template: definition[:response_template],
      auth_type: 'none',
      auth_config: values['secrets'],
      headers: definition[:headers],
      param_schema: definition[:param_schema],
      settings: definition[:settings],
      source_metadata: source_metadata(manifest, revision)
    }
  end

  def source_metadata(manifest, revision)
    {
      'repository' => repository_name,
      'path' => folder,
      'version' => (manifest['version'].presence || '0.0.0').to_s,
      'revision' => revision
    }
  end
end
