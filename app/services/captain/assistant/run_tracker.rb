class Captain::Assistant::RunTracker
  DEFAULT_AGENT_NAME = 'chatwoot_assistant'.freeze

  attr_reader :entries, :faq_ids, :document_ids, :cited_document_ids, :scenario_ids, :citations

  def initialize(agent_name: DEFAULT_AGENT_NAME)
    @agent_name = agent_name
    @entries = []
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

    arguments.to_h { |key, value| [key.to_s, value] }
  end
end
