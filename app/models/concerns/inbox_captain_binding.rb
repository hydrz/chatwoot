module InboxCaptainBinding
  extend ActiveSupport::Concern

  included do
    has_one :captain_inbox, dependent: :destroy, class_name: 'CaptainInbox'
    has_one :captain_assistant, through: :captain_inbox, class_name: 'Captain::Assistant'
  end

  def active_bot?
    super || captain_active?
  end

  def captain_active?
    captain_inbox.present? && captain_assistant.present?
  end
end
