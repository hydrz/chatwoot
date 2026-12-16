class Captain::Llm::EmbeddingService
  DEFAULT_EMBEDDING_MODEL = 'text-embedding-3-small'.freeze

  class EmbeddingsError < StandardError; end

  def self.embedding_model
    ENV.fetch('CAPTAIN_EMBEDDING_MODEL', nil).presence || DEFAULT_EMBEDDING_MODEL
  end

  def initialize
    Llm::Config.initialize!
  end

  def call(content)
    return [] if content.blank?

    RubyLLM.embed(content, model: self.class.embedding_model).vectors
  rescue RubyLLM::Error => e
    raise EmbeddingsError, "Failed to create an embedding: #{e.message}"
  end
end
