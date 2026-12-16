require 'rails_helper'

RSpec.describe Captain::Conversation::ResponseBuilderJob, type: :job do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :pending) }
  let!(:incoming_message) do
    create(:message, conversation: conversation, inbox: inbox, account: account,
                     message_type: :incoming, content: 'How do I reset my password?')
  end

  describe '#perform' do
    it 'writes the assistant reply as an outgoing message and increments account usage' do
      runner = instance_double(Captain::Assistant::AgentRunnerService,
                               generate_response: 'Use the Forgot Password link.')
      allow(Captain::Assistant::AgentRunnerService).to receive(:new).and_return(runner)

      described_class.perform_now(conversation, assistant, incoming_message.id)

      reply = conversation.messages.where(message_type: :outgoing, private: false).last
      expect(reply.content).to eq('Use the Forgot Password link.')
      expect(reply.sender).to eq(assistant)
      expect(account.reload.custom_attributes['captain_responses_usage']).to eq(1)
    end

    it 'discards the turn when the conversation is no longer pending' do
      conversation.update!(status: :open)
      runner = instance_double(Captain::Assistant::AgentRunnerService)
      expect(Captain::Assistant::AgentRunnerService).not_to receive(:new)

      described_class.perform_now(conversation, assistant, incoming_message.id)

      expect(conversation.messages.outgoing.where(private: false)).to be_empty
    end

    it 'discards the turn when a newer incoming message arrives during generation' do
      runner = instance_double(Captain::Assistant::AgentRunnerService)
      allow(runner).to receive(:generate_response) do
        create(:message, conversation: conversation, inbox: inbox, account: account,
                         message_type: :incoming, content: 'Actually, never mind')
        'Stale answer'
      end
      allow(Captain::Assistant::AgentRunnerService).to receive(:new).and_return(runner)

      described_class.perform_now(conversation, assistant, incoming_message.id)

      expect(conversation.messages.outgoing.where(private: false)).to be_empty
      expect(account.reload.custom_attributes['captain_responses_usage']).to be_nil
    end

    it 'hands off and creates no public reply when the FAQ cannot answer' do
      create(:captain_inbox, captain_assistant: assistant, inbox: inbox)
      fake_chat = FakeLlmChat.new
      embedding_service = instance_double(Captain::Llm::EmbeddingService, call: Array.new(1536, 0.1))
      allow(Captain::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
      allow(Captain::AssistantResponse).to receive(:search).and_return(Captain::AssistantResponse.none)
      allow(Llm::Config).to receive(:with_api_key).and_yield(fake_chat)
      fake_chat.on_ask = lambda do |chat, prompt|
        faq_tool = chat.tools.find { |tool| tool.name == 'faq_lookup' }
        handoff_tool = chat.tools.find { |tool| tool.name == 'handoff' }
        faq_tool.execute(query: prompt)
        handoff_tool.execute(reason: 'No matching FAQ')
        chat.reply_content = 'I will transfer you to a human agent.'
      end

      described_class.perform_now(conversation, assistant, incoming_message.id)

      expect(conversation.reload).to be_open
      note = conversation.messages.where(private: true).last
      expect(note.content).to include('AI handoff')
      expect(conversation.messages.outgoing.where(private: false)).to be_empty
      expect(account.reload.custom_attributes['captain_responses_usage']).to be_nil
    end
  end
end
