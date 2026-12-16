class Captain::Assistant < ApplicationRecord
  self.table_name = 'captain_assistants'

  DESCRIPTION_LENGTH_LIMIT = 500
  DEFAULT_TEMPERATURE = 0.5

  store_accessor :config, :instructions, :temperature, :feature_citation, :feature_faq, :feature_memory,
                 :product_name, :handoff_message

  belongs_to :account
  has_many :assistant_responses, class_name: 'Captain::AssistantResponse', dependent: :destroy_async
  has_many :captain_inboxes, class_name: 'CaptainInbox', foreign_key: :captain_assistant_id, inverse_of: :captain_assistant, dependent: :destroy_async
  has_many :inboxes, through: :captain_inboxes

  validates :name, presence: true
  validates :description, presence: true, length: { maximum: DESCRIPTION_LENGTH_LIMIT }
  validates :account_id, presence: true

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

  def config_value(key, default)
    (config || {}).to_h.stringify_keys.fetch(key.to_s, default)
  end
end
