class CopilotThread < ApplicationRecord
  self.table_name = 'copilot_threads'

  TITLE_LENGTH = 80

  belongs_to :user
  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant', optional: true

  has_many :messages, class_name: 'CopilotMessage', dependent: :destroy_async
  has_many :runs, class_name: 'CopilotRun', dependent: :destroy_async

  validates :account_id, :user_id, presence: true
  validate :assistant_belongs_to_account

  before_validation :ensure_title

  scope :ordered, -> { order(updated_at: :desc, id: :desc) }

  def generate_title!(content)
    return if title.present?

    text = content.to_s.strip
    update!(title: text.truncate(TITLE_LENGTH, omission: '')) if text.present?
  end

  def push_event_data
    {
      id: id,
      account_id: account_id,
      user_id: user_id,
      assistant_id: assistant_id,
      title: title,
      assistant: assistant&.push_event_data,
      created_at: created_at.iso8601,
      updated_at: updated_at.iso8601
    }
  end

  private

  def ensure_title
    self.title = '' if title.nil?
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end
end
