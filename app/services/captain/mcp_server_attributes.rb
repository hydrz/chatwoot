class Captain::McpServerAttributes
  FIELDS = %w[
    name url auth_type auth_header enabled status last_error assistant_id code
    auth_config oauth_credentials tools
  ].freeze

  def initialize(params:)
    @params = params
  end

  def to_h
    attrs = source_attributes.slice(*FIELDS)
    normalize_hashes(attrs)
    attrs['tools'] = normalize_tools(attrs['tools']) if attrs.key?('tools')
    normalize_auth_type(attrs)
    attrs
  end

  private

  def source_attributes
    source = @params[:mcp_server].presence || @params
    raw = if source.respond_to?(:to_unsafe_h)
            source.to_unsafe_h
          elsif source.respond_to?(:to_h)
            source.to_h
          else
            {}
          end
    raw.deep_stringify_keys
  end

  def normalize_hashes(attrs)
    %w[auth_config oauth_credentials].each do |key|
      attrs[key] = normalize_hash(attrs[key]) if attrs.key?(key)
    end
  end

  def normalize_tools(tools)
    normalized = tools.respond_to?(:to_unsafe_h) ? tools.to_unsafe_h : tools
    return normalized unless normalized.is_a?(Array)

    normalized.map { |tool| normalize_tool(tool) }
  end

  def normalize_tool(tool)
    values = tool.respond_to?(:to_h) ? tool.to_h.deep_stringify_keys : {}
    %w[param_sources settings].each do |key|
      values[key] = normalize_hash(values[key]) if values.key?(key)
    end
    values
  end

  def normalize_hash(value)
    return {} unless value.respond_to?(:to_h)

    value.to_h.deep_stringify_keys
  rescue StandardError
    {}
  end

  def normalize_auth_type(attrs)
    return unless attrs.key?('auth_type')

    auth_header = attrs['auth_header'].presence || top_level_auth_header
    attrs['auth_type'] = canonical_auth_type(attrs['auth_type'], auth_header)
  end

  def top_level_auth_header
    value = @params[:auth_header]
    value.respond_to?(:to_str) ? value.to_str : value
  end

  def canonical_auth_type(value, auth_header)
    type = value.to_s
    return 'api_key' if type == 'token' && auth_header.present?
    return 'bearer' if type == 'token'
    return 'oauth2' if type == 'oauth'

    type
  end
end
