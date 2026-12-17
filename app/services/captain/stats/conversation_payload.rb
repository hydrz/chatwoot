class Captain::Stats::ConversationPayload
  def initialize(conversation:, last_message:)
    @conversation = conversation
    @last_message = last_message
  end

  def to_h
    return {} unless @conversation

    identity_payload.merge(metadata_payload).merge(last_message_payload)
  end

  private

  def identity_payload
    {
      id: @conversation.id,
      display_id: @conversation.display_id,
      status: @conversation.status
    }
  end

  def metadata_payload
    {
      contact_id: @conversation.contact_id,
      contact_name: @conversation.contact&.name,
      inbox_id: @conversation.inbox_id,
      inbox_name: @conversation.inbox&.name,
      assignee_id: @conversation.assignee_id,
      assignee_name: @conversation.assignee&.available_name,
      created_at: @conversation.created_at&.to_i,
      last_activity_at: @conversation.last_activity_at&.to_i
    }
  end

  def last_message_payload
    return { last_message: nil } unless @last_message

    {
      last_message: {
        id: @last_message.id,
        content: @last_message.content,
        created_at: @last_message.created_at.to_i
      }
    }
  end
end
