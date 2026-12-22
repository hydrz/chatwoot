require 'rails_helper'

RSpec.describe Whatsapp::Funnel::HandoffRules do
  describe '.match' do
    it 'matches Tier C substances case-insensitively' do
      expect(described_class.match('Do you supply Semaglutide for lab research?')).to eq('tier_c:semaglutide')
      expect(described_class.match('Need pricing for TIRZEPATIDE and BPC')).to eq('tier_c:tirzepatide')
      expect(described_class.match('Can you include Bac Water?')).to eq('tier_c:bac water')
      expect(described_class.match('Looking for PT-141 10mg')).to eq('tier_c:pt-141')
      expect(described_class.match('Any SS31 available?')).to eq('tier_c:ss31')
    end

    it 'matches large-order quantity signals' do
      expect(described_class.match('We need 500 vials for Q3')).to eq('large_order:quantity')
      expect(described_class.match('Quote for 120 kits please')).to eq('large_order:quantity')
      expect(described_class.match('Ordering 1000 units')).to eq('large_order:quantity')
      expect(described_class.match('Need 250 boxes')).to eq('large_order:quantity')
      expect(described_class.match('Looking for 300 pcs')).to eq('large_order:quantity')
    end

    it 'matches large-order dollar amount signals' do
      expect(described_class.match('Our budget is $5000')).to eq('large_order:amount')
      expect(described_class.match('Order around $ 12000')).to eq('large_order:amount')
    end

    it 'matches large-order keywords' do
      expect(described_class.match('Do you offer wholesale rates?')).to eq('large_order:keyword')
      expect(described_class.match('We are a regional distributor')).to eq('large_order:keyword')
      expect(described_class.match('Interested in a large order')).to eq('large_order:keyword')
      expect(described_class.match('Bulk pricing please')).to eq('large_order:keyword')
    end

    it 'matches short Tier C acronyms only on word boundaries' do
      expect(described_class.match('Do you stock HGH 191AA?')).to eq('tier_c:hgh')
      expect(described_class.match('Price for epo, please')).to eq('tier_c:epo')
      expect(described_class.match('Please send the report and deposit details')).to be_nil
    end

    it 'returns nil when no rule matches or text is blank' do
      expect(described_class.match('Hello, please send your catalog')).to be_nil
      expect(described_class.match('Looking for 10 vials around $250')).to be_nil
      expect(described_class.match('')).to be_nil
      expect(described_class.match(nil)).to be_nil
    end
  end
end
