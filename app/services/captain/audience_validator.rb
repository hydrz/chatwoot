class Captain::AudienceValidator
  COMBINATORS = %w[all any and or].freeze
  SOURCES = %w[contact conversation].freeze
  OPERATORS = %w[equal_to not_equal_to includes present not_present contains does_not_contain
                 is_present is_not_present].freeze

  attr_reader :errors

  def initialize(audience)
    @audience = audience
    @errors = []
  end

  def valid?
    @errors = []
    validate_node(@audience, 0)
    @errors.empty?
  end

  def self.valid?(audience)
    new(audience).valid?
  end

  private

  def validate_node(node, depth)
    return add_error('audience must be an object') unless node.is_a?(Hash)

    if group?(node)
      validate_group(node, depth)
    else
      validate_condition(node)
    end
  end

  def validate_group(node, depth)
    add_error('audience group cannot be nested more than one level') if depth > 1
    combinator = field(node, 'combinator') || field(node, 'operator')
    add_error('invalid combinator') unless COMBINATORS.include?(combinator.to_s)
    conditions = field(node, 'conditions')
    return add_error('conditions must be a non-empty array') unless conditions.is_a?(Array) && conditions.any?

    conditions.each { |child| validate_node(child, depth + 1) }
  end

  def validate_condition(node)
    source = field(node, 'source')
    add_error('invalid source') if source.present? && !SOURCES.include?(source.to_s)
    attribute_key = field(node, 'attribute_key')
    add_error('attribute_key is required') unless attribute_key.is_a?(String) && attribute_key.present?
    operator = (field(node, 'operator') || field(node, 'filter_operator')).to_s
    add_error('invalid operator') unless OPERATORS.include?(operator)
    validate_values(node, operator)
  end

  def validate_values(node, operator)
    return if %w[present not_present is_present is_not_present].include?(operator)

    values = field(node, 'values')
    return if values.is_a?(Array) && values.any?
    return if !values.is_a?(Array) && values.present?

    add_error('values are required')
  end

  def group?(node)
    field(node, 'conditions').is_a?(Array) || field(node, 'combinator').present?
  end

  def field(node, key)
    node[key] || node[key.to_sym]
  end

  def add_error(message)
    @errors << message
    nil
  end
end
