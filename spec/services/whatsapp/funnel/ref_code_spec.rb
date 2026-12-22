require 'rails_helper'

RSpec.describe Whatsapp::Funnel::RefCode do
  describe '.extract' do
    it 'extracts the referral code from a standard REF tag' do
      expect(described_class.extract('Hello, I came from REF:LAB-2026_A')).to eq('LAB-2026_A')
    end

    it 'extracts lowercase ref tags with optional whitespace' do
      expect(described_class.extract('hi ref:   partner_01 please send catalog')).to eq('partner_01')
    end

    it 'returns the first code when multiple REF tags appear' do
      expect(described_class.extract('REF:FIRST_1 and REF:SECOND_2')).to eq('FIRST_1')
    end

    it 'does not match HREF or other words ending in REF' do
      expect(described_class.extract('Visit HREF:example_123 or href:abc')).to be_nil
    end

    it 'returns nil when no REF code is present or input is blank' do
      expect(described_class.extract('Hi, interested in peptides')).to be_nil
      expect(described_class.extract('')).to be_nil
      expect(described_class.extract(nil)).to be_nil
    end

    it 'returns nil when the code does not start with an alphanumeric character' do
      expect(described_class.extract('REF: -invalid')).to be_nil
    end
  end
end
