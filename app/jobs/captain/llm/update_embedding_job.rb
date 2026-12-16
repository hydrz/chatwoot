class Captain::Llm::UpdateEmbeddingJob < ApplicationJob
  queue_as :low

  def perform(response)
    return if response.blank?

    embedding = Captain::Llm::EmbeddingService.new.call(embedding_content(response))
    response.update!(embedding: embedding)
  end

  private

  def embedding_content(response)
    "#{response.question}: #{response.answer}"
  end
end
