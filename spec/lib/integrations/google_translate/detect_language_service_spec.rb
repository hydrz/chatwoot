require 'rails_helper'
require 'google/cloud/translate/v3'

describe Integrations::GoogleTranslate::DetectLanguageService do
  let(:account) { create(:account) }
  let(:message) { create(:message, account: account, content: 'muchas muchas gracias') }
  let(:hook) { create(:integrations_hook, :google_translate, account: account) }
  let(:translate_client) { double }

  before do
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    allow(Google::Cloud::Translate::V3::TranslationService::Client).to receive(:new).and_return(translate_client)
    allow(translate_client).to receive(:detect_language).and_return(Google::Cloud::Translate::V3::DetectLanguageResponse
      .new({ languages: [{ language_code: 'es', confidence: 0.71875 }] }))
  end

  describe '#perform' do
    it 'detects and updates the conversation language' do
      described_class.new(hook: hook, message: message).perform
      expect(translate_client).to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('es')
      expect(message.conversation.reload.additional_attributes['conversation_language_sample_length']).to eq(message.content.length)
    end

    it 'skips language detection for a stored file-backed key' do
      credentials = { 'type' => 'external_account', 'credential_source' => { 'file' => 'unsupported' } }
      hook.update_columns(settings: hook.settings.merge('credentials' => credentials)) # rubocop:disable Rails/SkipsModelValidations

      HookJob.perform_now(hook, 'message.created', { message: message })

      expect(Google::Cloud::Translate::V3::TranslationService::Client).not_to have_received(:new)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to be_nil
    end

    it 're-detects when a conversation has a language but no recorded sample length' do
      message.conversation.update!(additional_attributes: { conversation_language: 'en' })

      described_class.new(hook: hook, message: message).perform

      expect(translate_client).to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('es')
      expect(message.conversation.reload.additional_attributes['conversation_language_sample_length']).to eq(message.content.length)
    end

    it 're-detects when the stored sample is under 50 characters and the new message is longer' do
      message.conversation.update!(
        additional_attributes: { conversation_language: 'en', conversation_language_sample_length: 13 }
      )

      described_class.new(hook: hook, message: message).perform

      expect(translate_client).to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('es')
      expect(message.conversation.reload.additional_attributes['conversation_language_sample_length']).to eq(message.content.length)
    end

    it 'will not update the conversation language once the stored sample locks it at 50 characters' do
      message.update!(content: 'a' * 80)
      message.conversation.update!(
        additional_attributes: { conversation_language: 'en', conversation_language_sample_length: 50 }
      )

      described_class.new(hook: hook, message: message).perform

      expect(translate_client).not_to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('en')
      expect(message.conversation.reload.additional_attributes['conversation_language_sample_length']).to eq(50)
    end

    it 'will not update the conversation language when the new message is not longer than the stored sample' do
      message.conversation.update!(
        additional_attributes: { conversation_language: 'en', conversation_language_sample_length: message.content.length }
      )

      described_class.new(hook: hook, message: message).perform

      expect(translate_client).not_to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to eq('en')
    end

    it 'will not update the conversation language if the message is not incoming' do
      message.update!(message_type: :outgoing)
      described_class.new(hook: hook, message: message).perform
      expect(translate_client).not_to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to be_nil
    end

    it 'will not execute if the message content is blank' do
      message.update!(content: nil)
      described_class.new(hook: hook, message: message).perform
      expect(translate_client).not_to have_received(:detect_language)
      expect(message.conversation.reload.additional_attributes['conversation_language']).to be_nil
    end
  end
end
