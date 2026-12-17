class Captain::Assistant::RunTracker
  DEFAULT_AGENT_NAME = 'chatwoot_assistant'.freeze
  RESULT_PREVIEW_LENGTH = 500

  attr_reader :entries, :events, :faq_ids, :document_ids, :cited_document_ids, :scenario_ids, :citations

  def initialize(agent_name: DEFAULT_AGENT_NAME, source: nil)
    @agent_name = agent_name
    @source = source
    @entries = []
    @events = []
    @faq_ids = []
    @document_ids = []
    @cited_document_ids = []
    @scenario_ids = []
    @citations = []
    @current_entry = nil
    @handoff = false
    @handoff_reason_category = nil
    @final_action = nil
  end

  def record_tool_call(name, arguments = {})
    entry = current_entry
    entry['tool_calls'] << { 'name' => name.to_s, 'arguments' => stringify_arguments(arguments) }
    @events << {
      'type' => 'tool',
      'name' => name.to_s,
      'arguments' => stringify_arguments(arguments),
      'status' => 'running',
      'started_at' => Time.current
    }
  end

  def record_tool_result(name, result, status: 'completed')
    event = @events.reverse.find { |item| item['type'] == 'tool' && item['name'] == name.to_s && item['status'] == 'running' }
    event ||= begin
      new_event = { 'type' => 'tool', 'name' => name.to_s, 'arguments' => {}, 'status' => 'running', 'started_at' => Time.current }
      @events << new_event
      new_event
    end
    duration = ((Time.current - event['started_at']) * 1000).round
    event.delete('started_at')
    event['status'] = status
    event['duration_ms'] = duration
    event['result_preview'] = result.to_s.truncate(RESULT_PREVIEW_LENGTH)
  end

  def record_failed_tool_result(name, error)
    record_tool_result(name, error.respond_to?(:message) ? error.message : error.to_s, status: 'failed')
  end

  def record_handoff_action(from_title:, to_title:, reason: nil)
    @events << {
      'type' => 'handoff',
      'from' => { 'title' => from_title.to_s },
      'to' => { 'title' => to_title.to_s },
      'reason' => reason.to_s
    }
  end

  def record_faq_responses(responses)
    responses.each do |response|
      @faq_ids << response.id if response.id
      record_document_source(response.documentable)
    end
  end

  def record_scenario_handoff(scenario)
    @scenario_ids << scenario.id if scenario.id
    @agent_name = scenario.agent_name
    @current_entry = nil
  end

  def record_handoff(reason_category: nil)
    @handoff = true
    @handoff_reason_category = reason_category
  end

  def handoff?
    @handoff
  end

  def agent_name
    @agent_name
  end

  def record_final_response(content, reasoning: nil)
    entry = current_entry
    entry['content'] = { 'response' => content.to_s }
    entry['content']['reasoning'] = reasoning if reasoning.present?
  end

  def record_final_action(action)
    @final_action = action.to_s
  end

  def final_action
    @final_action || (@handoff ? 'handoff' : 'replied')
  end

  def run_context
    current_entry if entries.empty?
    last_entry = entries.last
    last_entry['final_action'] = final_action
    last_entry['handoff_reason_category'] = @handoff_reason_category if @handoff_reason_category.present?
    last_entry['source'] = @source if @source.present? && @source != 'conversation'
    entries
  end

  private

  def current_entry
    @current_entry ||= begin
      entry = { 'role' => 'assistant', 'agent_name' => @agent_name, 'tool_calls' => [] }
      entries << entry
      entry
    end
  end

  def record_document_source(document)
    return unless document.is_a?(Captain::Document)

    @document_ids << document.id
    return unless citable_document?(document)

    @cited_document_ids << document.id
    return if @citations.any? { |citation| citation[:id] == document.id }

    @citations << {
      id: document.id,
      name: document.name.presence || document.external_link,
      url: document.external_link
    }
  end

  def citable_document?(document)
    return false if document.pdf?
    return false if document.external_link.blank?

    Captain::PublicUrlValidator.valid?(document.external_link)
  end

  def stringify_arguments(arguments)
    return {} unless arguments.is_a?(Hash)

    arguments.transform_keys(&:to_s)
  end
end
