require 'rails_helper'

RSpec.describe Integrations::GoogleTranslate::LanguageNormalizer do
  describe '.normalize' do
    it 'normalizes Rails-style locale codes to Google-supported codes' do
      expect(described_class.normalize('zh_CN')).to eq('zh-CN')
      expect(described_class.normalize('zh_TW')).to eq('zh-TW')
      expect(described_class.normalize('pt_BR')).to eq('pt-BR')
    end

    it 'falls back to the base language when the regional variant is not supported' do
      expect(described_class.normalize('en_US')).to eq('en')
      expect(described_class.normalize('de_AT')).to eq('de')
    end

    it 'maps Google legacy aliases' do
      expect(described_class.normalize('iw')).to eq('he')
      expect(described_class.normalize('zh_HK')).to eq('zh-TW')
    end

    it 'returns supported language codes unchanged' do
      expect(described_class.normalize('la')).to eq('la')
      expect(described_class.normalize('zh-CN')).to eq('zh-CN')
    end

    it 'returns nil for unsupported languages' do
      expect(described_class.normalize('xx_YY')).to be_nil
    end
  end
end
