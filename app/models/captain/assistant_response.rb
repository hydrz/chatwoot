class Captain::AssistantResponse < ApplicationRecord
  self.table_name = 'captain_assistant_responses'

  belongs_to :assistant, class_name: 'Captain::Assistant'
  belongs_to :account
  belongs_to :documentable, polymorphic: true, optional: true
  has_neighbors :embedding

  enum :status, { approved: 1 }

  validates :question, presence: true
  validates :answer, presence: true
  validate :assistant_belongs_to_account

  before_validation :ensure_account

  after_commit :enqueue_embedding_update, on: [:create, :update], if: :embedding_update_required?

  scope :ordered, -> { order(created_at: :desc, id: :desc) }
  scope :matching, lambda { |term|
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(term.to_s.downcase)}%"
    where(arel_table[:question].lower.matches(pattern).or(arel_table[:answer].lower.matches(pattern)))
  }

  def self.search(owner, query_embedding, limit: 5)
    return none if query_embedding.blank?

    scope = approved
    case owner
    when Captain::Assistant
      scope = scope.where(assistant_id: owner.id, account_id: owner.account_id)
    when Account
      scope = scope.where(account_id: owner.id)
    end
    scope.nearest_neighbors(:embedding, query_embedding, distance: 'cosine').limit(limit)
  end

  private

  def ensure_account
    self.account ||= assistant&.account
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end

  def embedding_update_required?
    saved_change_to_question? || saved_change_to_answer? || embedding.nil?
  end

  def enqueue_embedding_update
    Captain::Llm::UpdateEmbeddingJob.perform_later(self)
  end
end
