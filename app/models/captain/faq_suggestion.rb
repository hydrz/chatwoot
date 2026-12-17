class Captain::FaqSuggestion < ApplicationRecord
  self.table_name = 'captain_faq_suggestions'

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant'
  has_many :faq_observations, class_name: 'Captain::FaqObservation', foreign_key: :faq_suggestion_id,
                              inverse_of: :faq_suggestion, dependent: :destroy

  has_neighbors :embedding

  enum :status, { open: 0, approved: 1, dismissed: 2 }

  validates :question, :answer, :language, presence: true
  validate :assistant_belongs_to_account

  before_validation :ensure_account

  scope :for_assistant, lambda { |assistant|
    where(assistant_id: assistant.is_a?(Captain::Assistant) ? assistant.id : assistant)
  }
  scope :ordered, -> { order(source_count: :desc, created_at: :desc, id: :desc) }
  scope :matching, lambda { |term|
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(term.to_s.downcase)}%"
    where(arel_table[:question].lower.matches(pattern).or(arel_table[:answer].lower.matches(pattern)))
  }

  def self.search(assistant, query_embedding, language:, limit: 5)
    return none if query_embedding.blank?

    where(assistant_id: assistant.id, account_id: assistant.account_id, language: language)
      .nearest_neighbors(:embedding, query_embedding, distance: 'cosine')
      .limit(limit)
  end

  private

  def ensure_account
    self.account ||= assistant&.account
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end
end
