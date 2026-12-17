class Captain::CustomTool < ApplicationRecord
  self.table_name = 'captain_custom_tools'

  SLUG_FORMAT = /\A[a-z0-9_]+\z/
  HTTP_METHODS = %w[GET POST PUT PATCH DELETE].freeze
  AUTH_TYPES = %w[none bearer api_key basic].freeze
  MAX_SLUG_LENGTH = 64

  belongs_to :account
  belongs_to :assistant, class_name: 'Captain::Assistant', optional: true

  validates :title, :endpoint_url, :slug, presence: true
  validates :slug, format: { with: SLUG_FORMAT }, if: -> { slug.present? }
  validates :http_method, inclusion: { in: HTTP_METHODS }
  validates :auth_type, inclusion: { in: AUTH_TYPES }
  validate :assistant_belongs_to_account
  validate :slug_unique_in_scope

  before_validation :ensure_account
  before_validation :assign_slug

  scope :enabled, -> { where(enabled: true) }
  scope :global, -> { where(assistant_id: nil) }

  private

  def ensure_account
    self.account ||= assistant&.account
  end

  def assign_slug
    return if slug.present?

    base = "custom_#{title.to_s.parameterize(separator: '_')}".truncate(MAX_SLUG_LENGTH, omission: '')
    base = 'custom_tool' if base == 'custom_'
    self.slug = unique_slug(base)
  end

  def unique_slug(base)
    candidate = base
    (2..6).each do |attempt|
      return candidate unless slug_scope.where(slug: candidate).exists?

      candidate = "#{base.truncate(MAX_SLUG_LENGTH - 2, omission: '')}_#{attempt}"
    end
    errors.add(:slug, I18n.t('captain.custom_tool.slug_generation_failed'))
    base
  end

  def slug_scope
    scope = self.class.where(account_id: account_id)
    scope = scope.where(assistant_id: assistant_id)
    scope = scope.where.not(id: id) if persisted?
    scope
  end

  def slug_unique_in_scope
    return if slug.blank? || account_id.blank?

    errors.add(:slug, :taken) if slug_scope.where(slug: slug).exists?
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end
end
