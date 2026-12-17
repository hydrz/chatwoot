require 'rails_helper'

RSpec.describe ConversationOutcome, type: :model do
  let(:outcome) { build(:conversation_outcome) }

  it 'is valid with the factory defaults' do
    expect(outcome).to be_valid
  end

  it 'lists supported handoff reason categories' do
    expect(described_class::HANDOFF_REASON_CATEGORIES).to include(
      'customer_request', 'missing_knowledge', 'unsupported_request', 'policy_restriction', 'tool_failure'
    )
  end
end
