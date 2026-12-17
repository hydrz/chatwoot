class Copilot::ApprovalService
  def initialize(run:, decision:)
    @run = run
    @decision = decision.to_s
  end

  def perform
    result = nil
    @run.with_lock do
      approval_message = @run.message
      approval = approval_message&.message.to_h['approval'] || {}
      result = decide(approval_message, approval)
    end
    result
  rescue Copilot::ConversationActionService::Error => e
    { success: false, error: e.message }
  end

  private

  def decide(message, approval)
    unless @run.awaiting_approval? && approval['status'] == 'awaiting_approval'
      return { success: false, error: I18n.t('captain.copilot.approval_already_decided') }
    end

    if @decision == 'approve'
      execute_action(approval)
      finalize(message, approval, 'approved')
    else
      finalize(message, approval, 'rejected')
    end
    { success: true, message: message.reload }
  end

  def execute_action(approval)
    conversation = find_conversation
    raise Copilot::ConversationActionService::Error, 'Conversation not found' unless conversation

    Copilot::ConversationActionService.new(
      action: approval['action'],
      params: approval['params'],
      conversation: conversation,
      user: @run.user
    ).perform
  end

  def find_conversation
    conversation_id = (@run.context || {})['conversation_id']
    @run.account.conversations.find_by(id: conversation_id) if conversation_id.present?
  end

  def finalize(message, approval, status)
    updated_approval = approval.merge('status' => status)
    updated_approval['progress'] = progress_payload if status == 'approved'
    @run.update!(status: status)
    message.update!(
      message: message.message.to_h.merge('status' => status, 'approval' => updated_approval)
    )
  end

  def progress_payload
    { 'finished' => true, 'stopped' => false, 'done' => 1, 'total' => 1, 'applied' => 1, 'not_changed' => 0 }
  end
end
