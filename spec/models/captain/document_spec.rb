require 'rails_helper'

RSpec.describe Captain::Document, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }

  def build_document(**attrs)
    build(:captain_document, assistant: assistant, account: account, skip_processing: true, **attrs)
  end

  describe 'validations' do
    it 'is valid with a web URL' do
      expect(build_document(external_link: 'https://example.com/docs')).to be_valid
    end

    it 'requires the assistant to belong to the same account' do
      other_assistant = create(:captain_assistant)
      document = build_document(assistant: other_assistant)

      expect(document).not_to be_valid
      expect(document.errors[:assistant]).to include('is invalid')
    end

    it 'requires external_link to be unique per assistant' do
      create(:captain_document, assistant: assistant, account: account, external_link: 'https://example.com/unique',
                                skip_processing: true)

      expect(build_document(external_link: 'https://example.com/unique')).not_to be_valid

      other_assistant = create(:captain_assistant, account: account)
      expect(build_document(assistant: other_assistant, external_link: 'https://example.com/unique')).to be_valid
    end

    it 'rejects content longer than 200,000 characters' do
      document = build_document(content: 'a' * 200_001)

      expect(document).not_to be_valid
      expect(document.errors[:content]).to be_present
    end

    it 'validates PDF content type and size' do
      document = build_document
      document.pdf_file.attach(io: StringIO.new('plain text, not a pdf'), filename: 'manual.pdf', content_type: 'text/plain')

      expect(document).not_to be_valid
      expect(document.errors[:pdf_file]).to be_present

      wrong_type = build_document
      wrong_type.pdf_file.attach(io: StringIO.new('%PDF-1.4'), filename: 'manual.pdf', content_type: 'application/pdf')
      allow(wrong_type.pdf_file.blob).to receive(:byte_size).and_return(11.megabytes)

      expect(wrong_type).not_to be_valid
      expect(wrong_type.errors[:pdf_file]).to be_present
    end

    it 'does not allow pdf_file and markdown_file together' do
      document = build_document
      document.pdf_file.attach(io: StringIO.new('%PDF-1.4'), filename: 'manual.pdf', content_type: 'application/pdf')
      document.markdown_file.attach(io: StringIO.new('# Notes'), filename: 'notes.md', content_type: 'text/markdown')

      expect(document).not_to be_valid
      expect(document.errors[:base]).to be_present
    end

    it 'requires content for Markdown documents' do
      document = build_document(external_link: 'MARKDOWN: guide_abcd1234.md', content: nil)

      expect(document).not_to be_valid
      expect(document.errors[:content]).to be_present
    end

    it 'fills content, status, and external link for markdown_content documents' do
      document = build_document(external_link: nil, content: nil, name: 'guide.md', markdown_content: '# Guide')

      expect(document).to be_valid
      expect(document.content).to eq('# Guide')
      expect(document).to be_available
      expect(document.external_link).to match(/\AMARKDOWN: guide_[0-9a-f]{8}\.md\z/)
      expect(document).to be_markdown
      expect(document.name).to eq('guide')
    end

    it 'synthesizes the PDF external link and name from the uploaded file' do
      document = build_document(external_link: nil, name: nil)
      document.pdf_file.attach(io: StringIO.new('%PDF-1.4'), filename: 'Manual.pdf', content_type: 'application/pdf')

      expect(document).to be_valid
      expect(document.external_link).to match(/\APDF: Manual_\d{14}\.pdf\z/)
      expect(document.name).to eq('Manual')
      expect(document).to be_pdf
      expect(document).not_to be_web
    end
  end

  describe 'source helpers' do
    it 'detects web and pdf documents' do
      web_document = build_document(external_link: 'https://example.com/help')
      pdf_document = build_document(external_link: 'PDF: manual_20240101000000.pdf')

      expect(web_document).to be_web
      expect(web_document).not_to be_pdf
      expect(pdf_document).to be_pdf
      expect(pdf_document).not_to be_web
    end
  end

  describe 'content fingerprint' do
    it 'stores the SHA256 fingerprint in metadata and detects changes' do
      document = create(:captain_document, assistant: assistant, account: account, content: 'Original content',
                                           skip_processing: true)

      expect(document.metadata['content_fingerprint']).to eq(Digest::SHA256.hexdigest('Original content'))
      expect(document.fingerprint_changed?('Original content')).to be(false)
      expect(document.fingerprint_changed?('Changed content')).to be(true)
    end
  end

  describe 'callbacks' do
    it 'increments captain_documents_usage after creation' do
      expect do
        create(:captain_document, assistant: assistant, account: account, skip_processing: true)
      end.to change { account.reload.custom_attributes['captain_documents_usage'].to_i }.by(1)
    end

    it 'enqueues crawl processing for web documents' do
      expect do
        create(:captain_document, assistant: assistant, account: account, external_link: 'https://example.com/docs',
                                  skip_processing: false)
      end.to have_enqueued_job(Captain::Documents::CrawlJob)
    end

    it 'enqueues parser processing for PDF uploads' do
      document = build(:captain_document, assistant: assistant, account: account, skip_processing: false)
      document.pdf_file.attach(io: StringIO.new('%PDF-1.4'), filename: 'manual.pdf', content_type: 'application/pdf')

      expect { document.save! }.to have_enqueued_job(Captain::Documents::ParserJob)
    end

    it 'enqueues response building for markdown_content documents' do
      expect do
        create(:captain_document, assistant: assistant, account: account, external_link: nil, content: nil,
                                  markdown_content: '# Guide', skip_processing: false)
      end.to have_enqueued_job(Captain::Documents::ResponseBuilderJob)
    end
  end
end
