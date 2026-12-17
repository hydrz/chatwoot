require 'rails_helper'

RSpec.describe Captain::Documents::PdfTextExtractionService, type: :service do
  it 'extracts text from a PDF file and returns the page count' do
    result = described_class.new(Rails.root.join('spec/assets/sample.pdf').to_s).perform

    expect(result[:content]).to include('Simple PDF File')
    expect(result[:page_count]).to eq(2)
  end

  it 'accepts raw PDF bytes' do
    bytes = File.binread(Rails.root.join('spec/assets/sample.pdf'))

    result = described_class.new(bytes).perform

    expect(result[:content]).to include('Simple PDF File')
  end
end
