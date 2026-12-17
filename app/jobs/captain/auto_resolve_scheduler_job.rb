class Captain::AutoResolveSchedulerJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    CaptainInbox.includes(:inbox).find_each do |captain_inbox|
      inbox = captain_inbox.inbox
      next unless inbox&.captain_active?

      Captain::InboxAutoResolveJob.perform_later(inbox)
    end
  end
end
