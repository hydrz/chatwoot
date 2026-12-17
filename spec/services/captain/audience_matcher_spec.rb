require 'rails_helper'

RSpec.describe Captain::AudienceMatcher do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account, status: :pending) }

  def audience(condition)
    { 'combinator' => 'all', 'conditions' => [condition] }
  end

  it 'matches contact custom attributes with equal_to' do
    rule = audience('source' => 'contact', 'attribute_key' => 'city', 'operator' => 'equal_to', 'values' => ['上海'])
    conversation.contact.update!(custom_attributes: { 'city' => '北京' })
    expect(described_class.new(audience: rule, conversation: conversation).matches?).to be(false)

    conversation.contact.update!(custom_attributes: { 'city' => '上海' })
    expect(described_class.new(audience: rule, conversation: conversation).matches?).to be(true)
  end

  it 'supports any combinators, includes, and presence operators' do
    rule = {
      'combinator' => 'any',
      'conditions' => [
        { 'source' => 'conversation', 'attribute_key' => 'labels', 'operator' => 'includes', 'values' => ['vip'] },
        { 'source' => 'contact', 'attribute_key' => 'email', 'operator' => 'present' }
      ]
    }
    conversation.update!(label_list: ['vip'])

    expect(described_class.new(audience: rule, conversation: conversation).matches?).to be(true)
  end

  it 'validates unknown operators and malformed trees' do
    expect(Captain::AudienceValidator.valid?(audience('source' => 'contact', 'attribute_key' => 'city',
                                                      'operator' => 'equal_to'))).to be(false)
    expect(Captain::AudienceValidator.valid?({ 'combinator' => 'all', 'conditions' => 'nope' })).to be(false)
    expect(Captain::AudienceValidator.valid?(
             audience('source' => 'contact', 'attribute_key' => 'city', 'operator' => 'equal_to', 'values' => ['上海'])
           )).to be(true)
  end
end
