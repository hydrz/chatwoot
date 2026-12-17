class CopilotRun < ApplicationRecord
  self.table_name = 'copilot_runs'

  STATUSES = %w[queued processing completed failed stopped awaiting_approval approved rejected].freeze
  ACTIVE_STATUSES = %w[queued processing].freeze

  belongs_to :account
  belongs_to :user
  belongs_to :copilot_thread
  belongs_to :message, class_name: 'CopilotMessage', foreign_key: :copilot_message_id, optional: true, inverse_of: :run

  validates :type, :status, presence: true
  validates :status, inclusion: { in: STATUSES }

  before_validation :assign_default_type

  scope :active, -> { where(status: ACTIVE_STATUSES) }

  STATUSES.each do |status_name|
    define_method("#{status_name}?") { status == status_name }
  end

  def active?
    ACTIVE_STATUSES.include?(status)
  end

  private

  def assign_default_type
    self.type ||= 'Copilot::Runs::Chat'
  end
end
