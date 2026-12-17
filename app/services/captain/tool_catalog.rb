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
    tools
  end

  def self.custom_tools_for(assistant)
    bound = assistant.custom_tools.enabled.to_a
    global = assistant.account.captain_custom_tools.enabled.where(assistant_id: nil).to_a
    (bound + global).uniq(&:slug)
  end
end
