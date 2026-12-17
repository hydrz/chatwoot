FactoryBot.define do
  factory :captain_faq_suggestion, class: 'Captain::FaqSuggestion' do
    association :assistant, factory: :captain_assistant
    account { assistant.account }
    sequence(:question) { |n| "Suggested question #{n}?" }
    sequence(:answer) { |n| "Suggested answer #{n}" }
    language { 'en' }
    source_count { 1 }
    embedding { Array.new(1536, 0.1) }
  end
end
