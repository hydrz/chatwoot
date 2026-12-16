module AccountCaptainKnowledgeBase
  extend ActiveSupport::Concern

  CAPTAIN_RESPONSES_USAGE_KEY = 'captain_responses_usage'.freeze

  included do
    has_many :captain_assistants, class_name: 'Captain::Assistant', dependent: :destroy_async
    has_many :captain_assistant_responses, class_name: 'Captain::AssistantResponse', dependent: :destroy_async
  end

  # Self-hosted installs release the Captain knowledge base through an
  # installation-level switch instead of the premium plan flag; cloud
  # accounts keep the regular feature-flag behaviour.
  def feature_enabled?(name)
    return true if name.to_s == 'captain_integration' && self_hosted_captain_integration_enabled?

    super
  end

  def increment_captain_response_usage
    with_lock do
      attributes = custom_attributes || {}
      usage = attributes[CAPTAIN_RESPONSES_USAGE_KEY].to_i + 1
      update!(custom_attributes: attributes.merge(CAPTAIN_RESPONSES_USAGE_KEY => usage))
    end
  end

  private

  def self_hosted_captain_integration_enabled?
    return false if ChatwootApp.chatwoot_cloud?

    config = InstallationConfig.find_by(name: 'CAPTAIN_INTEGRATION_ENABLED')
    config.blank? || ActiveModel::Type::Boolean.new.cast(config.value)
  end
end
