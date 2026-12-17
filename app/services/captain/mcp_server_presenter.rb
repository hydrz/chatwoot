class Captain::McpServerPresenter
  def initialize(server:)
    @server = server
  end

  def present
    identity_payload.merge(state_payload).merge(tools_payload)
  end

  private

  def identity_payload
    {
      id: @server.id,
      account_id: @server.account_id,
      assistant_id: @server.assistant_id,
      name: @server.name,
      url: @server.url,
      auth_type: @server.auth_type,
      auth_header: @server.auth_header
    }
  end

  def state_payload
    {
      status: @server.status,
      last_error: @server.last_error,
      enabled: @server.enabled,
      needs_review: @server.mcp_tools.any? { |tool| tool.review_state == 'changed' }
    }
  end

  def tools_payload
    {
      tools: @server.mcp_tools.select(&:approved?).map { |tool| tool_payload(tool) },
      created_at: @server.created_at.to_i,
      updated_at: @server.updated_at.to_i
    }
  end

  def tool_payload(tool)
    definition = tool.approved_definition.to_h.stringify_keys
    identity_payload_for_tool(tool, definition).merge(tool_settings_payload(tool, definition))
  end

  def identity_payload_for_tool(tool, definition)
    {
      id: tool.id,
      name: tool.name,
      captain_name: tool.captain_name,
      title: definition['title'],
      description: definition['description'].to_s,
      input_schema: definition['input_schema'] || {}
    }
  end

  def tool_settings_payload(tool, definition)
    {
      approved_digest: tool.approved_digest,
      param_sources: tool.param_sources.to_h,
      settings: tool.settings.to_h,
      enabled: tool.enabled,
      read_only: definition['read_only'] == true,
      requires_verified_customer: tool.requires_verified_customer?
    }
  end
end
