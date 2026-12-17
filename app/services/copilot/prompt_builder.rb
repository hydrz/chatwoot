class Copilot::PromptBuilder
  MAX_DOCUMENTS = 20
  MAX_SUMMARY_LENGTH = 240
  ACTION_CATALOG = %w[
    resolve_conversation add_label remove_label assign_agent assign_team set_priority add_private_note
  ].freeze

  def initialize(assistant:, account:, conversation:)
    @assistant = assistant
    @account = account
    @conversation = conversation
  end

  def perform
    sections = [base_prompt]
    append_assistant_instructions(sections)
    append_documents(sections)
    append_action_instructions(sections) if @conversation.present?
    sections.compact_blank.join("\n\n")
  end

  private

  def base_prompt
    <<~PROMPT.strip
      You are Captain, an AI copilot that helps support agents.
      Answer the agent's question using the available context and knowledge.
      Use the faq_lookup tool for knowledge base questions and web_search when it is available.
      If you cannot answer from the available information, say so instead of inventing details.
    PROMPT
  end

  def append_assistant_instructions(sections)
    return if @assistant.blank?

    lines = ["Assistant: #{@assistant.name}"]
    lines << "Description: #{@assistant.description}" if @assistant.description.present?
    lines << "Instructions: #{@assistant.instructions}" if @assistant.instructions.present?
    sections << lines.join("\n")
  end

  def append_documents(sections)
    documents = available_documents
    return if documents.empty?

    lines = documents.map do |name, external_link, content|
      "- #{name.presence || external_link}: #{summarize(content)}"
    end
    sections << "Available documents:\n#{lines.join("\n")}"
  end

  def available_documents
    return [] if @assistant.blank?

    Captain::Document.where(account_id: @account.id, assistant_id: @assistant.id, status: :available)
                     .order(:id).limit(MAX_DOCUMENTS)
                     .pluck(:name, :external_link, :content)
  end

  def summarize(content)
    content.to_s.gsub(/\s+/, ' ').strip.truncate(MAX_SUMMARY_LENGTH, omission: '')
  end

  def append_action_instructions(sections)
    sections << <<~PROMPT.strip
      A conversation is attached (#{@conversation.display_id}). If an action would help the agent, you may propose one
      of: #{ACTION_CATALOG.join(', ')}. Return JSON with a "content" reply and a "suggested_action" object containing
      "action" and optional "params" (for example {"action":"resolve_conversation","params":{}}). Only target the
      attached conversation. Do not propose actions when no conversation is attached.
    PROMPT
  end
end
