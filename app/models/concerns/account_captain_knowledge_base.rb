module AccountCaptainKnowledgeBase
  extend ActiveSupport::Concern

  CAPTAIN_RESPONSES_USAGE_KEY = 'captain_responses_usage'.freeze
  CAPTAIN_DOCUMENTS_USAGE_KEY = 'captain_documents_usage'.freeze

  included do
    has_many :captain_assistants, class_name: 'Captain::Assistant', dependent: :destroy_async
    has_many :captain_assistant_responses, class_name: 'Captain::AssistantResponse', dependent: :destroy_async
    has_many :captain_documents, class_name: 'Captain::Document', dependent: :destroy_async
    has_many :captain_faq_suggestions, class_name: 'Captain::FaqSuggestion', dependent: :destroy_async
    has_many :captain_faq_observations, class_name: 'Captain::FaqObservation', dependent: :destroy_async
    has_many :captain_scenarios, class_name: 'Captain::Scenario', dependent: :destroy_async
    has_many :captain_custom_tools, class_name: 'Captain::CustomTool', dependent: :destroy_async
    has_many :captain_agent_sessions, class_name: 'Captain::AgentSession', dependent: :destroy_async
    has_many :captain_message_reports, class_name: 'Captain::MessageReport', dependent: :destroy_async
    has_many :captain_mcp_servers, class_name: 'Captain::McpServer', dependent: :destroy_async
    has_many :conversation_outcomes, dependent: :destroy_async
  end

  def increment_captain_response_usage
    with_lock do
      attributes = custom_attributes || {}
      usage = attributes[CAPTAIN_RESPONSES_USAGE_KEY].to_i + 1
      update!(custom_attributes: attributes.merge(CAPTAIN_RESPONSES_USAGE_KEY => usage))
    end
  end

  def increment_captain_document_usage
    with_lock do
      attributes = custom_attributes || {}
      usage = attributes[CAPTAIN_DOCUMENTS_USAGE_KEY].to_i + 1
      update!(custom_attributes: attributes.merge(CAPTAIN_DOCUMENTS_USAGE_KEY => usage))
    end
  end
end
