class Captain::FaqObservation < ApplicationRecord
  self.table_name = 'captain_faq_observations'

  belongs_to :account
  belongs_to :conversation, class_name: '::Conversation'
  belongs_to :faq_suggestion, class_name: 'Captain::FaqSuggestion', optional: true,
                              inverse_of: :faq_observations

  enum :status, { attached: 0, discarded: 1 }

  validates :generated_question, :generated_answer, presence: true
end
