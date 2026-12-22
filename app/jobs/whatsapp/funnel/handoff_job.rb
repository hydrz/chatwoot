class Whatsapp::Funnel::HandoffJob < ApplicationJob
  queue_as :default

  HANDOFF_LABEL = 'human-handoff'.freeze

  def perform(message_id)
    unless Whatsapp::Funnel::Config.enabled?
      Rails.logger.warn('[WHATSAPP_FUNNEL] Skipping handoff job: AMIVALIS_FUNNEL_SERVICE_KEY is not configured')
      return
    end

    message = Message.find_by(id: message_id)
    return if message.blank?

    rule = Whatsapp::Funnel::HandoffRules.match(message.content)
    return if rule.blank?

    conversation = message.conversation
    return unless claim_handoff!(conversation, rule)

    apply_handoff(conversation, message, rule)
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP_FUNNEL] Handoff job failed for message #{message_id}: #{e.class} - #{e.message}")
  end

  private

  def claim_handoff!(conversation, rule)
    claimed = false
    conversation.with_lock do
      attrs = conversation.additional_attributes || {}
      next if attrs['wa_funnel_handoff'].present?

      updates = {
        'wa_funnel_handoff' => true,
        'wa_funnel_handoff_reason' => rule
      }
      conversation.update!(additional_attributes: attrs.merge(updates))
      claimed = true
    end
    claimed
  end

  def apply_handoff(conversation, message, rule)
    conversation.reload.add_labels([HANDOFF_LABEL])
    add_private_note(conversation, "Human handoff triggered by rule: #{rule}")
    record_handoff_step(conversation, message, rule)
  end

  def add_private_note(conversation, content)
    params = { content: content, private: true }
    Messages::MessageBuilder.new(nil, conversation.reload, params).perform
  end

  def record_handoff_step(conversation, message, rule)
    Whatsapp::Funnel::PlatformClient.new.record_step(
      chatwoot_conversation_id: conversation.id,
      step: 'handoff_requested',
      payload: { rule: rule, messageId: message.id }
    )
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP_FUNNEL] Handoff record_step failed for conversation #{conversation.id}: #{e.class} - #{e.message}")
  end
end
