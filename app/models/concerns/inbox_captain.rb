module InboxCaptain
  extend ActiveSupport::Concern

  include InboxBotStatus
  include InboxCaptainBinding
end
