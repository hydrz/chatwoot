class Captain::Tools::HandoffTool < RubyLLM::Tool
  description 'Transfer the conversation to a human agent when the FAQ cannot answer'
  parameters type: 'object',
             required: [],
             properties: {
               reason: { type: 'string', description: 'Why the conversation needs a human agent' }
             }

  def initialize(assistant, conversation:)
    @assistant = assistant
    @conversation = conversation
    super()
  end

  def name
    'handoff'
  end

  def execute(reason: nil)
    result = nil
    # Callers may hand us a conversation object with unsaved in-memory
    # changes (e.g. a display_id assigned locally); with_lock cannot run
    # on a dirty record, so resync with the persisted state first.
    @conversation.reload if @conversation.changed?
    @conversation.with_lock do
      if @conversation.pending?
        create_note(reason)
        @conversation.bot_handoff!
        result = 'Conversation handed off to a human agent'
      else
        result = 'Conversation has already been handed off'
      end
    end
    result
  end

  private

  def create_note(reason)
    content = ['AI handoff: conversation transferred to a human agent.', reason.presence].compact.join(' ')
    @conversation.messages.create!(
      message_type: :outgoing,
      private: true,
      sender: @assistant,
      account: @conversation.account,
      inbox: @conversation.inbox,
      content: content
    )
  end
end
