module Whatsapp::Funnel::HandoffRules
  TIER_C_SUBSTANCES = [
    'semaglutide',
    'tirzepatide',
    'retatrutide',
    'dulaglutide',
    'cagrisema',
    'tesamorelin',
    'sermorelin',
    'somatropin',
    'pt-141',
    'pt141',
    'gonadorelin',
    'oxytocin',
    'erythropoietin',
    'botulinum',
    'ss-31',
    'ss31',
    'bacteriostatic',
    'bac water'
  ].freeze

  # Short acronyms match on word boundaries only, so ordinary words such as
  # "report" or "deposit" never trigger a Tier C handoff.
  TIER_C_ACRONYMS = {
    'hgh' => /\bhgh\b/,
    'hcg' => /\bhcg\b/,
    'epo' => /\bepo\b/
  }.freeze

  LARGE_ORDER_RULES = {
    'large_order:quantity' => /\b\d{3,}\s*(vials?|kits?|units?|boxes|pcs)\b/i,
    'large_order:amount' => /\$\s?\d{4,}/,
    'large_order:keyword' => /bulk|wholesale|large order|distributor/i
  }.freeze

  module_function

  def match(text)
    return if text.blank?

    tier_c_match(text.to_s.downcase) || large_order_match(text.to_s)
  end

  def tier_c_match(normalized)
    matched_substance = TIER_C_SUBSTANCES.find { |substance| normalized.include?(substance) }
    return "tier_c:#{matched_substance}" if matched_substance

    matched_acronym = TIER_C_ACRONYMS.find { |_name, pattern| normalized.match?(pattern) }
    "tier_c:#{matched_acronym.first}" if matched_acronym
  end

  def large_order_match(text)
    matched_rule = LARGE_ORDER_RULES.find { |_name, pattern| text.match?(pattern) }
    matched_rule&.first
  end
end
