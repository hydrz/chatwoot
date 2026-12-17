class Captain::AssistantPlaygroundService
  def initialize(assistant:, params:)
    @assistant = assistant
    @params = params.respond_to?(:to_h) ? params.to_h.symbolize_keys : {}
  end

  def perform
    started_at = Time.current
    content, runner = run_runner
    duration_ms = ((Time.current - started_at) * 1000).round
    payload(content, runner, duration_ms)
  end

  private

  def run_runner
    runner = Captain::Assistant::AgentRunnerService.new(
      assistant: @assistant,
      conversation: nil,
      source: 'playground',
      playground_config: playground_config
    )
    [runner.generate_response(message_history: message_history), runner]
  end

  def payload(content, runner, duration_ms)
    tracker = runner.tracker
    trace = build_trace(tracker&.events || [])
    citations = build_citations(tracker)
    base_payload(content, tracker, trace, citations, duration_ms).merge(run_details: run_details(trace, duration_ms))
  end

  def base_payload(content, tracker, trace, citations, duration_ms)
    {
      request_id: @params[:request_id],
      response: content,
      content: content,
      agent_name: tracker&.agent_name || Captain::Assistant::AgentRunnerService::MAIN_AGENT_NAME,
      trace: trace,
      events: trace,
      citations: citations,
      duration_ms: duration_ms
    }
  end

  def run_details(trace, duration_ms)
    {
      handler: { type: 'assistant', id: @assistant.id, title: @assistant.name, temporary: false },
      events: trace,
      temporary_knowledge_attached: temporary_knowledge_attached?,
      duration_ms: duration_ms
    }
  end

  def message
    (@params[:message_content].presence || @params[:message].presence).to_s
  end

  def message_history
    history = raw_history.filter_map { |item| normalize_history_item(item) }
    return history if message.blank?

    last = history.last
    history << { role: 'user', content: message } unless last && last[:role] == 'user' && last[:content] == message
    history
  end

  def raw_history
    value = @params[:message_history] || @params[:conversation_history] || []
    value.respond_to?(:to_a) ? value.to_a : []
  end

  def normalize_history_item(item)
    values = item.respond_to?(:to_h) ? item.to_h.stringify_keys : {}
    role = values['role'].presence || values['sender'].presence
    content = values['content'].to_s
    return if role.blank? || content.blank?

    role = 'assistant' unless %w[user assistant].include?(role)
    { role: role, content: content }
  end

  def playground_config
    value = @params[:playground_config] || {}
    value.respond_to?(:to_h) ? value.to_h.deep_stringify_keys : {}
  end

  def temporary_knowledge_attached?
    playground_config['knowledge_text'].to_s.present?
  end

  def build_trace(events)
    events.map do |event|
      values = event.respond_to?(:to_h) ? event.to_h.stringify_keys : {}
      next values unless values['type'] == 'tool'

      normalize_tool_event(values)
    end
  end

  def normalize_tool_event(event)
    started_at = event.delete('started_at')
    duration_ms = event['duration_ms'] || (started_at ? ((Time.current - started_at) * 1000).round : 0)
    {
      type: 'tool',
      name: event['name'],
      arguments: event['arguments'] || {},
      result_preview: event['result_preview'].to_s,
      status: event['status'],
      duration_ms: duration_ms
    }
  end

  def build_citations(tracker)
    Array(tracker&.citations).map do |citation|
      name = citation[:name] || citation['name']
      url = citation[:url] || citation['url']
      { id: citation[:id] || citation['id'], title: name, name: name, url: url, link: url }
    end
  end
end
