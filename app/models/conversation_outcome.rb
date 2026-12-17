class ConversationOutcome < ApplicationRecord
  HANDOFF_REASON_CATEGORIES = %w[customer_request missing_knowledge unsupported_request policy_restriction tool_failure].freeze

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant'
  belongs_to :conversation
  belongs_to :inbox

  validates :account_id, :assistant_id, :conversation_id, :inbox_id, :started_at, presence: true

  scope :chronological, -> { order(:started_at, :id) }
  scope :covering, lambda { |time|
    where(arel_table[:started_at].lteq(time))
      .where(arel_table[:ended_at].eq(nil).or(arel_table[:ended_at].gteq(time)))
  }
end
