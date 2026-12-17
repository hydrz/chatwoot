class Captain::MessageReport < ApplicationRecord
  self.table_name = 'captain_message_reports'

  belongs_to :account
  belongs_to :conversation, class_name: '::Conversation'
  belongs_to :message
  belongs_to :user

  validates :report_reason, presence: true
  validate :message_belongs_to_account

  before_validation :assign_message_relations

  private

  def assign_message_relations
    return if message.blank?

    self.account ||= message.account
    self.conversation ||= message.conversation
  end

  def message_belongs_to_account
    return if message.blank? || account.blank?

    errors.add(:message, :invalid) if message.account_id != account_id
  end
end
