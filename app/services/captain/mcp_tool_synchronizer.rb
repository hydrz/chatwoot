require 'digest'
require 'json'

class Captain::McpToolSynchronizer
  def initialize(server:)
    @server = server
  end

  def perform(raw_tools)
    definitions = Array(raw_tools).filter_map { |tool| normalize_definition(tool) }
    live_tools = definitions.map { |definition| upsert_tool(definition) }
    {
      payload: live_tools,
      missing: missing_tool_names(definitions.map { |definition| definition['name'] })
    }
  end

  def normalize_definition(raw)
    tool = raw.respond_to?(:to_h) ? raw.to_h.stringify_keys : {}
    name = tool['name'].to_s
    return if name.blank?

    annotations = tool['annotations'].is_a?(Hash) ? tool['annotations'].deep_stringify_keys : {}
    {
      'name' => name,
      'title' => tool['title'],
      'description' => tool['description'].to_s,
      'input_schema' => input_schema_for(tool),
      'annotations' => annotations,
      'read_only' => read_only_tool?(tool, annotations)
    }
  end

  def self.digest_for(definition)
    "sha256:#{Digest::SHA256.hexdigest(JSON.generate(deep_sort(definition)))}"
  end

  def self.deep_sort(value)
    case value
    when Hash then sort_hash(value)
    when Array then value.map { |item| deep_sort(item) }
    else value
    end
  end

  def self.sort_hash(value)
    value.keys.map(&:to_s).sort.each_with_object({}) do |key, result|
      result[key] = deep_sort(value.key?(key) ? value[key] : value[key.to_sym])
    end
  end

  private

  def input_schema_for(tool)
    schema = tool['input_schema'] || tool['inputSchema']
    schema.is_a?(Hash) ? schema.deep_stringify_keys : {}
  end

  def read_only_tool?(tool, annotations)
    tool['read_only'] == true || tool['readOnly'] == true ||
      annotations['readOnlyHint'] == true || annotations['read_only_hint'] == true
  end

  def upsert_tool(definition)
    digest = self.class.digest_for(definition)
    tool = @server.mcp_tools.find_or_initialize_by(name: definition['name'])
    previous_digest = tool.approved_digest
    was_pending = tool.new_record? || tool.review_state == 'pending'
    assign_tool_attributes(tool, definition, digest, was_pending, previous_digest)
    tool.save!
    live_payload(definition, digest, tool, previous_digest, was_pending)
  end

  def assign_tool_attributes(tool, definition, digest, was_pending, previous_digest)
    if tool.new_record?
      assign_new_tool(tool, definition, digest)
    elsif was_pending || previous_digest != digest
      assign_existing_tool(tool, definition, digest, previous_digest)
    end
  end

  def assign_new_tool(tool, definition, digest)
    tool.assign_attributes(
      account: @server.account,
      captain_name: Captain::McpTool.captain_name_for(@server.id, definition['name']),
      approved_definition: definition,
      approved_digest: digest,
      enabled: false,
      review_state: 'pending'
    )
  end

  def assign_existing_tool(tool, definition, digest, previous_digest)
    state = previous_digest.present? && previous_digest != digest ? 'changed' : 'pending'
    tool.assign_attributes(approved_definition: definition, approved_digest: digest, review_state: state)
  end

  def live_payload(definition, digest, tool, previous_digest, was_pending)
    changed = previous_digest.present? && previous_digest != digest
    {
      name: definition['name'],
      title: definition['title'],
      description: definition['description'],
      input_schema: definition['input_schema'],
      read_only: definition['read_only'],
      digest: digest,
      approved: tool.approved? && !was_pending && !changed,
      changed: changed
    }
  end

  def missing_tool_names(live_names)
    @server.mcp_tools.reload.select(&:approved?).map(&:name).reject { |name| live_names.include?(name) }
  end
end
