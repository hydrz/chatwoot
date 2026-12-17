class Captain::ConversationCompletionService
  FEATURE = 'conversation_completion'.freeze
  OUTCOMES = %w[resolve waiting handoff].freeze

  def initialize(conversation:, assistant: nil)
    @conversation = conversation
    @assistant = assistant || conversation.inbox&.captain_assistant
  end

  def perform
    raw = Captain::Llm::ChatClient.ask(
      feature: FEATURE,
      account: @conversation.account,
      instructions: system_prompt,
      prompt: user_prompt
    )
    parse_outcome(raw)
  rescue StandardError => e
    Rails.logger.warn("Failed to evaluate conversation completion: #{e.message}")
    nil
  end

  private

  def parse_outcome(raw)
    parsed = Captain::Llm::JsonParser.parse_object(raw)
    return unless parsed.is_a?(Hash)

    outcome = (parsed['outcome'] || parsed[:outcome]).to_s.downcase
    outcome if OUTCOMES.include?(outcome)
  end

  def system_prompt
    <<~PROMPT.strip
      You decide what should happen to an inactive customer support conversation.
      Return only a strict JSON object: {"outcome": "resolve"}, {"outcome": "waiting"}, or {"outcome": "handoff"}.
      Use "resolve" when the customer's issue has been fully answered and nothing is pending.
      Use "waiting" when the assistant is waiting for the customer to reply.
      Use "handoff" when a human agent needs to take over.
    PROMPT
  end

  def user_prompt
    "Conversation transcript:\n#{transcript}"
  end

  def transcript
    entries = Captain::ConversationTranscript.new(conversation: @conversation).messages
    entries.map do |entry|
      "#{entry[:sender] == 'customer' ? 'Customer' : 'Support'}: #{entry[:text]}"
    end.join("\n")
  end
end
