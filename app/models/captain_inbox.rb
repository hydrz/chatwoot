class CaptainInbox < ApplicationRecord
  belongs_to :captain_assistant, class_name: 'Captain::Assistant'
  belongs_to :inbox

  validate :inbox_is_not_already_bound
  validate :assistant_and_inbox_share_account

  private

  def inbox_is_not_already_bound
    return if inbox_id.blank?
    return unless self.class.where(inbox_id: inbox_id).where.not(id: id).exists?

    errors.add(:inbox_id, :taken)
  end

  def assistant_and_inbox_share_account
    return if captain_assistant.blank? || inbox.blank?
    return if captain_assistant.account_id == inbox.account_id

    errors.add(:inbox, :invalid)
  end
end
