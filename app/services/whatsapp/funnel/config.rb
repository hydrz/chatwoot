module Whatsapp::Funnel::Config
  DEFAULT_PLATFORM_URL = 'https://amivalis.com'.freeze
  DEFAULT_INBOX_IDS = '10'.freeze
  DEFAULT_CATALOG_PDF_URL = 'https://amivalis.com/api/v1/files/catalog/amivalis-research-peptide-catalog.pdf'.freeze
  DEFAULT_STOREFRONT_URL = 'https://peptides.amivalis.com'.freeze

  module_function

  def platform_url
    ENV['AMIVALIS_PLATFORM_API_URL'].presence || DEFAULT_PLATFORM_URL
  end

  def service_key
    ENV['AMIVALIS_FUNNEL_SERVICE_KEY'].presence
  end

  def inbox_ids
    raw = ENV.fetch('AMIVALIS_FUNNEL_INBOX_IDS', DEFAULT_INBOX_IDS).to_s
    raw.split(',').filter_map do |id|
      stripped = id.strip
      stripped.to_i if stripped.match?(/\A\d+\z/)
    end
  end

  def catalog_pdf_url
    ENV['AMIVALIS_CATALOG_PDF_URL'].presence || DEFAULT_CATALOG_PDF_URL
  end

  def storefront_url
    ENV['AMIVALIS_STOREFRONT_URL'].presence || DEFAULT_STOREFRONT_URL
  end

  def enabled?
    service_key.present? && inbox_ids.any?
  end

  def target_inbox?(inbox_id)
    inbox_ids.include?(inbox_id.to_i)
  end
end
