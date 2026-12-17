class Captain::Assistant < ApplicationRecord
  self.table_name = 'captain_assistants'

  DESCRIPTION_LENGTH_LIMIT = 500
  DEFAULT_TEMPERATURE = 0.5

  store_accessor :config, :instructions, :temperature, :feature_citation, :feature_faq, :feature_memory,
                 :product_name, :handoff_message, :welcome_message, :resolution_message, :response_window,
                 :audience, :auto_resolve_mode, :auto_resolve_after, :send_inactivity_resolution_message,
                 :feature_contact_attributes, :help_center_portal_ids

  belongs_to :account
  has_many :assistant_responses, class_name: 'Captain::AssistantResponse', dependent: :destroy_async
  has_many :captain_inboxes, class_name: 'CaptainInbox', foreign_key: :captain_assistant_id, inverse_of: :captain_assistant, dependent: :destroy_async
  has_many :inboxes, through: :captain_inboxes
  has_many :scenarios, class_name: 'Captain::Scenario', dependent: :destroy_async
  has_many :custom_tools, class_name: 'Captain::CustomTool', dependent: :destroy_async
  has_many :agent_sessions, class_name: 'Captain::AgentSession', dependent: :destroy_async
  has_many :conversation_outcomes, class_name: 'ConversationOutcome', dependent: :destroy_async
  has_many :documents, class_name: 'Captain::Document', dependent: :destroy_async
  has_many :faq_suggestions, class_name: 'Captain::FaqSuggestion', dependent: :destroy_async
  has_many :mcp_servers, class_name: 'Captain::McpServer', dependent: :destroy_async

  validates :name, presence: true
  validates :description, presence: true, length: { maximum: DESCRIPTION_LENGTH_LIMIT }
  validates :account_id, presence: true
  validate :validate_auto_resolve_after
  validate :validate_audience_config
  validate :validate_help_center_portal_ids

  scope :ordered, -> { order(created_at: :desc, id: :desc) }

  def instructions
    config_value(:instructions, '')
  end

  def temperature
    config_value(:temperature, DEFAULT_TEMPERATURE).presence&.to_f || DEFAULT_TEMPERATURE
  end

  def feature_citation
    config_value(:feature_citation, false)
  end

  def feature_faq
    config_value(:feature_faq, false)
  end

  def feature_memory
    config_value(:feature_memory, false)
  end

  def product_name
    config_value(:product_name, nil)
  end

  def handoff_message
    config_value(:handoff_message, nil)
  end

  def welcome_message
    config_value(:welcome_message, nil)
  end

  def resolution_message
    config_value(:resolution_message, nil)
  end

  def response_window
    config_value(:response_window, 'always').presence || 'always'
  end

  def audience
    config_value(:audience, nil)
  end

  def auto_resolve_mode
    config_value(:auto_resolve_mode, nil).presence || account&.captain_auto_resolve_mode || 'evaluated'
  end

  def auto_resolve_after
    configured = config_value(:auto_resolve_after, nil)
    return configured.to_i if configured.present?

    account&.auto_resolve_after.presence&.to_i || 60
  end

  def send_inactivity_resolution_message
    value = config_value(:send_inactivity_resolution_message, true)
    return true if value.nil?

    ActiveModel::Type::Boolean.new.cast(value)
  end

  def feature_contact_attributes
    config_value(:feature_contact_attributes, false)
  end

  def help_center_portal_ids
    Array(config_value(:help_center_portal_ids, [])).filter_map { |id| Integer(id, exception: false) }.uniq
  end

  def response_guidelines
    self[:response_guidelines] || []
  end

  def guardrails
    self[:guardrails] || []
  end

  def engages?(conversation)
    Captain::EngagementService.new(assistant: self, conversation: conversation).engages?
  end

  def avatar_url
    ''
  end

  def push_event_data
    {
      id: id,
      name: name,
      avatar_url: avatar_url,
      type: 'captain_assistant'
    }
  end

  private

  def validate_auto_resolve_after
    configured = config_value(:auto_resolve_after, nil)
    return if configured.blank?

    value = configured.to_i
    return if value.between?(5, 1440) && (value % 5).zero?

    errors.add(:auto_resolve_after, :invalid)
  end

  def validate_audience_config
    return if audience.nil?
    return if Captain::AudienceValidator.valid?(audience)

    errors.add(:audience, :invalid)
  end

  def validate_help_center_portal_ids
    ids = validated_help_center_portal_ids
    return if ids == :empty
    return errors.add(:config, :invalid) if ids == :invalid
    return if account.blank? || account.portals.where(id: ids).count == ids.uniq.size

    errors.add(:config, :invalid)
  end

  def validated_help_center_portal_ids
    raw = config_value(:help_center_portal_ids, [])
    return :empty if raw.nil? || raw == []
    return :invalid unless raw.is_a?(Array)

    ids = raw.map { |id| Integer(id, exception: false) }
    invalid_portal_ids?(ids) ? :invalid : ids
  end

  def invalid_portal_ids?(ids)
    ids.any?(&:nil?) || ids.any? { |id| id <= 0 }
  end

  def config_value(key, default)
    (config || {}).to_h.stringify_keys.fetch(key.to_s, default)
  end
end
