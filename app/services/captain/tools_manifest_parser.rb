class Captain::ToolsManifestParser
  def initialize(data)
    @data = data.is_a?(Hash) ? data : {}
  end

  def fields
    return normalize_field_list(@data['fields']) if @data['fields'].is_a?(Array)

    normalize_field_list(@data['inputs'], section: 'inputs') +
      normalize_field_list(@data['secrets'], section: 'secrets', secret: true)
  end

  def tools
    Array(@data['tools']).filter_map { |tool| normalize_tool(tool) }
  end

  def configuration(values)
    normalized = values.respond_to?(:to_h) ? values.to_h.deep_stringify_keys : {}
    normalized.merge(
      'inputs' => (normalized['inputs'].is_a?(Hash) ? normalized['inputs'] : {}),
      'secrets' => (normalized['secrets'].is_a?(Hash) ? normalized['secrets'] : {})
    )
  end

  private

  def normalize_field_list(fields, section: 'inputs', secret: false)
    return [] unless fields.is_a?(Array)
    return normalize_configured_fields(fields, secret) if fields.all?(Hash) && fields.first&.key?('section')

    fields.map { |field| build_field(field, section, secret) }
  end

  def normalize_configured_fields(fields, secret)
    fields.map do |field|
      values = field.deep_stringify_keys
      secret ? values.merge('secret' => true, 'type' => values['type'].presence || 'password') : values
    end
  end

  def build_field(field, section, secret)
    values = field.is_a?(Hash) ? field.deep_stringify_keys : { 'name' => field.to_s }
    values['section'] ||= section
    values['label'] ||= values['name'].to_s.humanize
    values['type'] ||= field_type(values, secret)
    values['secret'] = true if secret
    values['required'] = values.fetch('required', false)
    values
  end

  def field_type(values, secret)
    (secret || values['secret']) ? 'password' : 'text'
  end

  def normalize_tool(tool)
    values = tool.is_a?(Hash) ? tool.deep_stringify_keys : {}
    title = values['title'].presence || values['name'].to_s.humanize.presence || 'Tool'
    {
      slug: tool_slug(values, title),
      title: title.to_s,
      description: values['description'].to_s,
      http_method: tool_http_method(values),
      endpoint_url: values['endpoint_url'].to_s,
      request_template: values['request_template'],
      response_template: values['response_template'],
      param_schema: Array(values['param_schema'] || values['parameters']),
      headers: hash_or_empty(values['headers']),
      settings: hash_or_empty(values['settings'])
    }
  end

  def tool_http_method(values)
    (values['http_method'].presence || values['method'].presence || 'GET').to_s.upcase
  end

  def hash_or_empty(value)
    value.is_a?(Hash) ? value : {}
  end

  def tool_slug(values, title)
    (values['slug'].presence || values['id'].presence ||
      "custom_#{title.parameterize(separator: '_')}".truncate(64, omission: '')).to_s
  end
end
