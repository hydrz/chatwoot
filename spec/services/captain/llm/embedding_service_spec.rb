require 'rails_helper'

RSpec.describe Captain::Llm::EmbeddingService, type: :service do
  let(:vectors) { Array.new(1536, 0.1) }
  let(:embedding_response) { Struct.new(:vectors).new(vectors) }

  describe '.embedding_model' do
    it 'defaults to text-embedding-3-small' do
      with_modified_env('CAPTAIN_EMBEDDING_MODEL' => nil) do
        expect(described_class.embedding_model).to eq('text-embedding-3-small')
      end
    end

    it 'uses the configured environment model' do
      with_modified_env('CAPTAIN_EMBEDDING_MODEL' => 'custom-embedding-model') do
        expect(described_class.embedding_model).to eq('custom-embedding-model')
      end
    end
  end

  describe '#call' do
    it 'embeds content with the configured model and returns the vector' do
      allow(RubyLLM).to receive(:embed).with('hello world', model: 'text-embedding-3-small').and_return(embedding_response)

      expect(described_class.new.call('hello world')).to eq(vectors)
    end

    it 'returns an empty vector for blank content' do
      expect(RubyLLM).not_to receive(:embed)

      expect(described_class.new.call('')).to eq([])
    end
  end
end
