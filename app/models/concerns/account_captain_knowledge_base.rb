module AccountCaptainKnowledgeBase
  extend ActiveSupport::Concern

  CAPTAIN_RESPONSES_USAGE_KEY = 'captain_responses_usage'.freeze

  included do
    has_many :captain_assistants, class_name: 'Captain::Assistant', dependent: :destroy_async
    has_many :captain_assistant_responses, class_name: 'Captain::AssistantResponse', dependent: :destroy_async
  end

  def increment_captain_response_usage
    with_lock do
      attributes = custom_attributes || {}
      usage = attributes[CAPTAIN_RESPONSES_USAGE_KEY].to_i + 1
      update!(custom_attributes: attributes.merge(CAPTAIN_RESPONSES_USAGE_KEY => usage))
    end
  end
end
