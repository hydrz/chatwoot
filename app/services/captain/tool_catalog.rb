class Captain::ToolCatalog
  BUILT_IN_TOOLS = [
    {
      id: 'faq_lookup',
      title: 'Search FAQs',
      description: 'Search the assistant FAQ knowledge base for relevant answers'
    },
    {
      id: 'handoff',
      title: 'Handoff to Human',
      description: 'Transfer the conversation to a human agent'
    }
  ].freeze

  def self.tools_for(assistant)
    tools = BUILT_IN_TOOLS.map(&:dup)
    custom_tools_for(assistant).each do |tool|
      tools << {
        id: tool.slug,
        title: tool.title,
        description: tool.description.to_s
      }
    end
    mcp_tools_for(assistant).each { |tool| tools << tool }
    tools
  end

  def self.mcp_tools_for(assistant)
    return [] unless assistant.respond_to?(:mcp_servers)

    assistant.mcp_servers.enabled.active.includes(:mcp_tools).flat_map do |server|
      server.mcp_tools.select(&:runtime_ready?).map do |tool|
        definition = tool.approved_definition.to_h.stringify_keys
        {
          id: tool.captain_name,
          title: definition['title'].presence || tool.name,
          description: definition['description'].to_s
        }
      end
    end
  end

  def self.custom_tools_for(assistant)
    bound = assistant.custom_tools.enabled.to_a
    global = assistant.account.captain_custom_tools.enabled.where(assistant_id: nil).to_a
    (bound + global).uniq(&:slug)
  end
end
