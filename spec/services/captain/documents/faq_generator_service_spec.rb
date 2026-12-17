require 'rails_helper'

RSpec.describe Captain::Documents::FaqGeneratorService, type: :service do
  let(:account) { create(:account) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:content) { 'Our refund window is 30 days from purchase.' }

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
  end

  it 'parses a fenced JSON array and calls the document feature router' do
    fake_chat.reply_content = <<~JSON
      ```json
      [
        {"question": "What is the refund window?", "answer": "30 days from purchase."},
        {"question": "  ", "answer": "ignored"}
      ]
      ```
    JSON
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original

    faqs = described_class.new(content: content, account: account).perform

    expect(faqs).to eq([{ question: 'What is the refund window?', answer: '30 days from purchase.' }])
    expect(Llm::FeatureRouter).to have_received(:resolve)
      .with(feature: 'document_faq_generation', account: account)
    expect(fake_chat.instructions).to include('strict JSON array')
    expect(fake_chat.instructions).to include('same language')
  end

  it 'extracts the JSON array when the response has extra text' do
    fake_chat.reply_content = 'Here are the FAQs: [{"question":"Q?","answer":"A."}] Thanks!'

    faqs = described_class.new(content: content, account: account).perform

    expect(faqs).to eq([{ question: 'Q?', answer: 'A.' }])
  end

  it 'returns an empty array and logs when the response cannot be parsed' do
    fake_chat.reply_content = 'not json at all'
    allow(Rails.logger).to receive(:warn)

    faqs = described_class.new(content: content, account: account).perform

    expect(faqs).to eq([])
    expect(Rails.logger).to have_received(:warn)
  end

  it 'caps the number of generated FAQs at 50' do
    items = (1..60).map { |index| { question: "Question #{index}?", answer: "Answer #{index}" } }
    fake_chat.reply_content = items.to_json

    faqs = described_class.new(content: content, account: account).perform

    expect(faqs.size).to eq(50)
  end

  it 'returns an empty array for blank content without calling the LLM' do
    expect(Llm::Config).not_to receive(:with_api_key)

    expect(described_class.new(content: '   ', account: account).perform).to eq([])
  end

  it 'supports overriding the feature for PDF generation' do
    fake_chat.reply_content = '[{"question":"PDF Q?","answer":"PDF A."}]'
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original

    described_class.new(content: content, account: account, feature: 'pdf_faq_generation').perform

    expect(Llm::FeatureRouter).to have_received(:resolve)
      .with(feature: 'pdf_faq_generation', account: account)
  end
end
