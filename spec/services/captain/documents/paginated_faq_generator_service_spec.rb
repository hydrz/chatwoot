require 'rails_helper'

RSpec.describe Captain::Documents::PaginatedFaqGeneratorService, type: :service do
  let(:account) { create(:account) }
  let(:fake_chat) { FakeLlmChat.new }

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  it 'splits content into paragraphs, uses the pdf feature, and dedupes questions' do
    content = [
      "# Section one\n\n#{'alpha ' * 900}",
      "# Section two\n\n#{'beta ' * 900}"
    ].join("\n\n")
    prompts = []
    fake_chat.on_ask = lambda do |chat, prompt|
      prompts << prompt
      chat.reply_content = if prompt.include?('# Section one')
                             [{ question: 'Shared question?', answer: 'One' },
                              { question: 'Section one?', answer: 'One' }].to_json
                           else
                             [{ question: 'Shared question?', answer: 'Two' },
                              { question: 'Section two?', answer: 'Two' }].to_json
                           end
    end
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original

    faqs = described_class.new(content: content, account: account).perform

    expect(prompts.size).to eq(2)
    expect(faqs.map { |faq| faq[:question] }).to eq(['Shared question?', 'Section one?', 'Section two?'])
    expect(faqs.first[:answer]).to eq('One')
    expect(Llm::FeatureRouter).to have_received(:resolve)
      .with(feature: 'pdf_faq_generation', account: account).twice
  end

  it 'returns an empty array for blank content' do
    expect(Llm::Config).not_to receive(:with_api_key)

    expect(described_class.new(content: '', account: account).perform).to eq([])
  end
end
