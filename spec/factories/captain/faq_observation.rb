FactoryBot.define do
  factory :captain_faq_observation, class: 'Captain::FaqObservation' do
    association :conversation
    account { conversation.account }
    generated_question { 'How do I reset my password?' }
    generated_answer { 'Use the forgot password link.' }
    language { 'en' }
    status { :attached }
  end
end
