require 'rails_helper'

RSpec.describe Captain::ArticleSyncJob, type: :job do
  let(:account) { create(:account) }
  let(:author) { create(:user, account: account, role: :administrator) }
  let(:portal) { create(:portal, account: account, custom_domain: 'docs.example.com') }
  let!(:assistant) { create(:captain_assistant, account: account, config: { 'help_center_portal_ids' => [portal.id] }) }
  let!(:unbound_assistant) { create(:captain_assistant, account: account) }
  let(:fake_chat) { FakeLlmChat.new }
  let(:embedding) { Array.new(1536, 0.25) }

  before do
    allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
    allow(Llm::FeatureRouter).to receive(:resolve).and_call_original
    embedding_service = instance_double(Captain::Llm::EmbeddingService, call: embedding)
    allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    fake_chat.reply_content = [{ question: 'How do I reset it?', answer: 'Use the link.' }].to_json
  end

  def create_published_article(title: 'Reset password', content: '<h1>Reset password</h1><p>Use the link.</p>')
    create(:article, account: account, portal: portal, author: author, title: title, content: content, status: :published)
  end

  def run_article_jobs
    perform_enqueued_jobs(only: Captain::ArticleSyncJob)
    perform_enqueued_jobs(only: Captain::Llm::UpdateEmbeddingJob)
  end

  it 'creates a document and FAQ responses with embeddings for bound assistants only' do
    article = nil
    expect do
      article = create_published_article
    end.to have_enqueued_job(described_class).with(kind_of(Integer))
    run_article_jobs

    document = assistant.documents.sole
    expect(document.name).to eq('Reset password')
    expect(document.external_link).to eq("https://docs.example.com/hc/#{portal.slug}/articles/#{article.slug}")
    expect(document.content).to include('Use the link.')
    expect(document.metadata['article_id']).to eq(article.id)
  end

  it 'creates FAQ responses with embeddings for bound assistants only' do
    create_published_article
    run_article_jobs

    response = assistant.documents.sole.assistant_responses.sole
    expect(response.question).to eq('How do I reset it?')
    expect(response.embedding).to be_present
    expect(unbound_assistant.documents).to be_empty
  end

  it 'updates the existing document and replaces FAQs when a published article is edited' do
    article = create_published_article
    run_article_jobs
    document = assistant.documents.sole

    fake_chat.reply_content = [{ question: 'New question?', answer: 'New answer.' }].to_json
    expect do
      article.update!(title: 'New title', content: '<p>Updated body.</p>')
    end.to have_enqueued_job(described_class).with(article.id)
    run_article_jobs

    expect(assistant.documents.count).to eq(1)
    expect(document.reload.name).to eq('New title')
    expect(document.content).to include('Updated body.')
    expect(document.assistant_responses.pluck(:question, :answer)).to eq([['New question?', 'New answer.']])
    expect(document.assistant_responses.sole.embedding).to be_present
  end

  it 'deletes the document and its responses when the article is unpublished' do
    article = create_published_article
    run_article_jobs
    document = assistant.documents.sole
    expect(document.assistant_responses).not_to be_empty

    expect do
      article.update!(status: :archived)
    end.to have_enqueued_job(described_class).with(article.id)
    perform_enqueued_jobs(only: described_class)

    expect(Captain::Document.exists?(document.id)).to be(false)
    expect(Captain::AssistantResponse.where(documentable_type: 'Captain::Document', documentable_id: document.id)).to be_empty
    expect(unbound_assistant.documents).to be_empty
  end

  it 'deletes the document and its responses when the article is destroyed' do
    article = create_published_article
    run_article_jobs
    document = assistant.documents.sole

    expect do
      article.destroy!
    end.to have_enqueued_job(described_class).with(article.id)
    perform_enqueued_jobs(only: described_class)

    expect(Captain::Document.exists?(document.id)).to be(false)
  end
end
