class Captain::AudienceMatcher
  CONTACT_STANDARD_KEYS = %w[name email phone_number identifier country_code city company_name created_at
                             last_activity_at referer blocked].freeze
  CONVERSATION_STANDARD_KEYS = %w[status priority assignee_id inbox_id team_id display_id campaign_id labels
                                  browser_language country_code referer created_at last_activity_at].freeze

  def initialize(audience:, conversation:)
    @audience = audience
    @conversation = conversation
  end

  def matches?
    return true if @audience.blank?

    evaluate_node(@audience)
  end

  alias perform matches?

  private

  def evaluate_node(node)
    return false unless node.is_a?(Hash)

    if group?(node)
      evaluate_group(node)
    else
      condition_matches?(node)
    end
  end

  def evaluate_group(node)
    combinator = (field(node, 'combinator') || field(node, 'operator')).to_s
    conditions = Array(field(node, 'conditions'))
    results = conditions.map { |child| evaluate_node(child) }
    %w[any or].include?(combinator) ? results.any? : results.all?
  end

  def condition_matches?(condition)
    source = source_for(condition)
    value = attribute_value(source, field(condition, 'attribute_key'))
    operator = (field(condition, 'operator') || field(condition, 'filter_operator')).to_s
    evaluate_operator(operator, value, condition_values(condition))
  end

  OPERATOR_ALIASES = {
    'is_present' => 'present', 'is_not_present' => 'not_present', 'contains' => 'includes'
  }.freeze

  def evaluate_operator(operator, value, values)
    case OPERATOR_ALIASES[operator] || operator
    when 'present'
      present_value?(value)
    when 'not_present'
      !present_value?(value)
    when 'equal_to', 'not_equal_to'
      evaluate_equality(operator, value, values)
    when 'includes', 'does_not_contain'
      evaluate_inclusion(operator, value, values)
    else
      false
    end
  end

  def evaluate_equality(operator, value, values)
    found = values.any? { |expected| equal_values?(value, expected) }
    operator == 'equal_to' ? found : !found
  end

  def evaluate_inclusion(operator, value, values)
    found = values.any? { |expected| includes_value?(value, expected) }
    operator == 'does_not_contain' ? !found : found
  end

  def group?(node)
    field(node, 'conditions').is_a?(Array) || field(node, 'combinator').present?
  end

  def field(hash, key)
    return unless hash.is_a?(Hash)

    hash[key] || hash[key.to_sym]
  end

  def source_for(condition)
    source = field(condition, 'source').presence
    return source.to_s if source.present?

    infer_source(field(condition, 'attribute_key').to_s)
  end

  def infer_source(attribute_key)
    return 'contact' if CONTACT_STANDARD_KEYS.include?(attribute_key)
    return 'conversation' if CONVERSATION_STANDARD_KEYS.include?(attribute_key)

    definition = @conversation.account.custom_attribute_definitions.find_by(attribute_key: attribute_key)
    return 'contact' if definition&.contact_attribute?

    'conversation'
  end

  def attribute_value(source, attribute_key)
    return if attribute_key.blank?

    if source == 'contact'
      contact_attribute_value(attribute_key)
    else
      conversation_attribute_value(attribute_key)
    end
  end

  def contact_attribute_value(attribute_key)
    contact = @conversation.contact
    value = hash_value(contact.custom_attributes, attribute_key)
    return value unless value.nil?

    value = hash_value(contact.additional_attributes, attribute_key)
    return value unless value.nil?
    return contact.public_send(attribute_key) if CONTACT_STANDARD_KEYS.include?(attribute_key)

    nil
  end

  def conversation_attribute_value(attribute_key)
    value = hash_value(@conversation.custom_attributes, attribute_key)
    return value unless value.nil?

    value = hash_value(@conversation.additional_attributes, attribute_key)
    return value unless value.nil?
    return @conversation.label_list if attribute_key == 'labels'
    return @conversation.public_send(attribute_key) if CONVERSATION_STANDARD_KEYS.include?(attribute_key)

    nil
  end

  def hash_value(hash, key)
    return if hash.blank?

    hash[key] || hash[key.to_sym]
  end

  def condition_values(condition)
    raw = field(condition, 'values')
    raw = field(condition, 'value') if raw.nil?
    Array(raw).compact
  end

  def present_value?(value)
    return false if value.nil?
    return false if value.is_a?(String) && value.strip.empty?
    return false if value.respond_to?(:empty?) && value.empty?

    true
  end

  def equal_values?(actual, expected)
    if actual.is_a?(Array)
      actual.any? { |item| normalize(item) == normalize(expected) }
    else
      normalize(actual) == normalize(expected)
    end
  end

  def includes_value?(actual, expected)
    case actual
    when Array
      actual.any? do |item|
        normalize(item) == normalize(expected) || item.to_s.downcase.include?(expected.to_s.downcase)
      end
    when String
      actual.downcase.include?(expected.to_s.downcase)
    else
      false
    end
  end

  def normalize(value)
    value.to_s.strip.downcase
  end
end
