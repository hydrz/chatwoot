class WhatsappFunnelListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return if message.blank?
    return unless eligible_incoming_message?(message)
    return unless funnel_enabled?

    conversation = message.conversation
    Whatsapp::Funnel::OrchestrateJob.perform_later(message.id) if funnel_not_started?(conversation)
    Whatsapp::Funnel::HandoffJob.perform_later(message.id)
  end

  private

  def eligible_incoming_message?(message)
    message.incoming? && !message.private? && Whatsapp::Funnel::Config.target_inbox?(message.inbox_id)
  end

  def funnel_enabled?
    return true if Whatsapp::Funnel::Config.enabled?

    Rails.logger.warn('[WHATSAPP_FUNNEL] Skipping funnel: AMIVALIS_FUNNEL_SERVICE_KEY is not configured')
    false
  end

  def funnel_not_started?(conversation)
    (conversation.additional_attributes || {})['wa_funnel_stage'].blank?
  end
end
