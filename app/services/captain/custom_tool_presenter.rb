class Captain::CustomToolPresenter
  def initialize(account:)
    @account = account
    @scenarios = account.captain_scenarios.enabled.to_a
  end

  def present(tool)
    identity_payload(tool)
      .merge(request_payload(tool))
      .merge(metadata_payload(tool))
  end

  private

  def identity_payload(tool)
    {
      id: tool.id,
      account_id: tool.account_id,
      assistant_id: tool.assistant_id,
      slug: tool.slug,
      title: tool.title,
      description: tool.description,
      enabled: tool.enabled,
      source_metadata: tool.source_metadata,
      created_at: tool.created_at.to_i,
      updated_at: tool.updated_at.to_i
    }
  end

  def request_payload(tool)
    {
      http_method: tool.http_method,
      endpoint_url: tool.endpoint_url,
      request_template: tool.request_template,
      response_template: tool.response_template,
      auth_type: tool.auth_type,
      auth_config: tool.auth_config,
      headers: tool.headers,
      param_schema: tool.param_schema,
      settings: tool.settings
    }
  end

  def metadata_payload(tool)
    {
      enabled_scenarios_count: enabled_scenarios_count(tool)
    }
  end

  def enabled_scenarios_count(tool)
    @scenarios.count do |scenario|
      next false if tool.assistant_id.present? && scenario.assistant_id != tool.assistant_id

      Array(scenario.tools).include?(tool.slug)
    end
  end
end
