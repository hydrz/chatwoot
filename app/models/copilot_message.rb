class CopilotMessage < ApplicationRecord
  self.table_name = 'copilot_messages'

  include Events::Types

  enum :message_type, { user: 0, assistant: 1, assistant_approval: 2, assistant_progress: 3, assistant_thinking: 4 }

  belongs_to :account
  belongs_to :copilot_thread
  has_one :run, class_name: 'CopilotRun', foreign_key: :copilot_message_id, inverse_of: :message

  validate :validate_message_payload

  after_create_commit :generate_thread_title, if: :user?
  after_create_commit :dispatch_created_event, unless: :placeholder?
  after_update_commit :dispatch_updated_event

  def content
    payload['content'].to_s
  end

  def push_event_data
    {
      id: id,
      account_id: account_id,
      copilot_thread_id: copilot_thread_id,
      copilot_thread: thread_summary,
      message_type: message_type,
      message: message,
      created_at: created_at.iso8601,
      updated_at: updated_at.iso8601
    }
  end

  private

  def payload
    (message || {}).to_h.with_indifferent_access
  end

  def thread_summary
    {
      id: copilot_thread_id,
      title: copilot_thread&.title,
      assistant_id: copilot_thread&.assistant_id
    }
  end

  def validate_message_payload
    return unless user?

    errors.add(:base, I18n.t('captain.copilot_message_required')) if content.strip.blank?
  end

  def placeholder?
    assistant? && payload['status'] == 'processing' && content.blank?
  end

  def generate_thread_title
    copilot_thread.generate_title!(content) if copilot_thread.present?
  end

  def dispatch_created_event
    Rails.configuration.dispatcher.dispatch(COPILOT_MESSAGE_CREATED, Time.zone.now, message: self)
  end

  def dispatch_updated_event
    Rails.configuration.dispatcher.dispatch(COPILOT_MESSAGE_UPDATED, Time.zone.now, message: self)
  end
end
