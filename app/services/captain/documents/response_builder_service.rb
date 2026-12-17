class Captain::Documents::ResponseBuilderService
  def initialize(document)
    @document = document
  end

  def perform
    @document.assistant_responses.destroy_all
    faqs = @document.content.present? ? generate_faqs : []
    faqs.each { |faq| create_response(faq) }
    record_generation(faqs.size)
  end

  private

  def generate_faqs
    if @document.pdf?
      Captain::Documents::PaginatedFaqGeneratorService.new(content: @document.content, account: @document.account).perform
    else
      Captain::Documents::FaqGeneratorService.new(content: @document.content, account: @document.account).perform
    end
  end

  def create_response(faq)
    @document.assistant_responses.create!(
      assistant: @document.assistant,
      account: @document.account,
      question: faq[:question] || faq['question'],
      answer: faq[:answer] || faq['answer'],
      status: :approved
    )
  end

  def record_generation(count)
    @document.merge_metadata!(
      'faq_generation' => { 'count' => count, 'generated_at' => Time.current.iso8601 }
    )
  end
end
