require 'rails_helper'

RSpec.describe Integrations::GoogleSpeech::ProcessorService do
  let(:account) { create(:account) }
  let(:hook) { create(:integrations_hook, :google_translate, account: account) }
  let(:conversation) { create(:conversation, account: account, additional_attributes: { 'conversation_language' => 'zh_CN' }) }
  let(:message) do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox,
                     content: nil, message_type: :incoming)
  end
  let(:client) { instance_double(Integrations::GoogleSpeech::Client) }
  let(:cloudflare_client) { instance_double(Integrations::CloudflareSpeech::Client) }
  let(:processor) { described_class.new(hook: hook) }

  before do
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    allow(Integrations::GoogleSpeech::Client).to receive(:build).and_return(client)
    allow(Integrations::CloudflareSpeech::Client).to receive(:new)
      .and_raise(Integrations::CloudflareSpeech::Client::NotConfigured)
  end

  it 'transcribes an ogg audio file with the best alternative for each result' do
    allow(client).to receive(:recognize).and_return(
      'results' => [
        {
          'languageCode' => 'zh-CN',
          'alternatives' => [
            { 'transcript' => '你好', 'confidence' => 0.7 },
            { 'transcript' => '你好，请问', 'confidence' => 0.95 }
          ]
        },
        {
          'alternatives' => [
            { 'transcript' => '需要什么帮助', 'confidence' => 0.9 },
            { 'transcript' => '需要什么', 'confidence' => 0.6 }
          ]
        }
      ]
    )

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(client).to have_received(:recognize).with(
      config: {
        languageCode: 'zh-CN',
        alternativeLanguageCodes: %w[en-US es-ES],
        encoding: 'OGG_OPUS',
        sampleRateHertz: 48_000
      },
      audio_content: 'ogg-bytes'
    )
    expect(message.reload.content).to be_nil
    expect(message.content_attributes).to include(
      'transcription' => '你好，请问 需要什么帮助',
      'transcription_status' => 'completed',
      'transcription_language' => 'zh-CN'
    )
  end

  it 'omits encoding for mp4 so Google can detect it from the file header' do
    allow(client).to receive(:recognize).and_return('results' => [])

    processor.transcribe(message, 'mp4-bytes', content_type: 'audio/mp4')

    expect(client).to have_received(:recognize).with(
      config: { languageCode: 'zh-CN', alternativeLanguageCodes: %w[en-US es-ES] },
      audio_content: 'mp4-bytes'
    )
  end

  it 'marks unsupported audio content types without calling the API' do
    processor.transcribe(message, 'webm-bytes', content_type: 'audio/webm')

    expect(Integrations::GoogleSpeech::Client).not_to have_received(:build)
    expect(message.reload.content_attributes['transcription_status']).to eq('failed_unsupported')
  end

  it 'marks the transcription failed and logs when the API call fails' do
    allow(client).to receive(:recognize).and_raise(Integrations::GoogleSpeech::Client::ApiError, 'audio too long')
    allow(Rails.logger).to receive(:error)

    expect { processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg') }.not_to raise_error

    expect(message.reload.content_attributes).to include('transcription_status' => 'failed')
    expect(message.content_attributes['transcription']).to be_nil
    expect(Rails.logger).to have_received(:error).with(/audio too long/)
  end

  it 'merges the transcription translation for google translate auto-translate accounts' do
    account.update!(auto_translate: true, translation_provider: 'google_translate', locale: 'zh_CN')
    conversation.update!(additional_attributes: { 'conversation_language' => 'es' })
    allow(client).to receive(:recognize).and_return(
      'results' => [{ 'languageCode' => 'es-ES', 'alternatives' => [{ 'transcript' => 'Hola' }] }]
    )
    translate_processor = instance_double(Integrations::GoogleTranslate::ProcessorService)
    allow(Integrations::GoogleTranslate::ProcessorService).to receive(:new).with(hook: hook).and_return(translate_processor)
    allow(translate_processor).to receive(:translate).with('Hola', 'zh-CN').and_return('你好')

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(message.reload.translations).to eq('zh-CN' => '你好')
    expect(message.translation_provider).to eq('google_translate')
    expect(message.content).to be_nil
  end

  it 'skips translation when the transcription language matches the target base language' do
    account.update!(auto_translate: true, translation_provider: 'google_translate', locale: 'zh_CN')
    conversation.update!(additional_attributes: { 'conversation_language' => 'zh_TW' })
    allow(client).to receive(:recognize).and_return(
      'results' => [{ 'languageCode' => 'zh-TW', 'alternatives' => [{ 'transcript' => '你好' }] }]
    )
    allow(Integrations::GoogleTranslate::ProcessorService).to receive(:new)

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(Integrations::GoogleTranslate::ProcessorService).not_to have_received(:new)
    expect(message.reload.translations).to be_nil
  end

  it 'uses Cloudflare first without requiring the Google format table and records the provider' do
    allow(Integrations::CloudflareSpeech::Client).to receive(:new).and_return(cloudflare_client)
    allow(cloudflare_client).to receive(:recognize).and_return(text: '你好', language: 'zh')

    processor.transcribe(message, 'webm-bytes', content_type: 'audio/webm')

    expect(cloudflare_client).to have_received(:recognize).with(audio_content: 'webm-bytes', language: 'zh')
    expect(Integrations::GoogleSpeech::Client).not_to have_received(:build)
    expect(message.reload.content).to be_nil
    expect(message.content_attributes).to include(
      'transcription' => '你好',
      'transcription_status' => 'completed',
      'transcription_language' => 'zh-CN',
      'transcription_provider' => 'cloudflare'
    )
  end

  it 'omits the Cloudflare language hint when the conversation language is unknown' do
    conversation.update!(additional_attributes: {})
    allow(Integrations::CloudflareSpeech::Client).to receive(:new).and_return(cloudflare_client)
    allow(cloudflare_client).to receive(:recognize).and_return(text: 'Hola', language: 'es')

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(cloudflare_client).to have_received(:recognize).with(audio_content: 'ogg-bytes', language: nil)
    expect(message.reload.content_attributes).to include(
      'transcription' => 'Hola',
      'transcription_language' => 'es',
      'transcription_provider' => 'cloudflare'
    )
  end

  it 'falls back to Google when Cloudflare fails' do
    allow(Integrations::CloudflareSpeech::Client).to receive(:new).and_return(cloudflare_client)
    allow(cloudflare_client).to receive(:recognize)
      .and_raise(Integrations::CloudflareSpeech::Client::ApiError, 'Workers AI unavailable')
    allow(client).to receive(:recognize).and_return(
      'results' => [{ 'languageCode' => 'zh-CN', 'alternatives' => [{ 'transcript' => '你好' }] }]
    )
    allow(Rails.logger).to receive(:error)

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(cloudflare_client).to have_received(:recognize)
    expect(client).to have_received(:recognize)
    expect(Rails.logger).to have_received(:error).with(/Workers AI unavailable/)
    expect(message.reload.content_attributes).to include(
      'transcription' => '你好',
      'transcription_status' => 'completed',
      'transcription_language' => 'zh-CN',
      'transcription_provider' => 'google'
    )
  end

  it 'falls back to Google when Cloudflare returns empty text' do
    allow(Integrations::CloudflareSpeech::Client).to receive(:new).and_return(cloudflare_client)
    allow(cloudflare_client).to receive(:recognize).and_return(text: '   ', language: nil)
    allow(client).to receive(:recognize).and_return(
      'results' => [{ 'languageCode' => 'zh-CN', 'alternatives' => [{ 'transcript' => '你好' }] }]
    )

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(client).to have_received(:recognize)
    expect(message.reload.content_attributes).to include(
      'transcription' => '你好',
      'transcription_provider' => 'google'
    )
  end

  it 'uses Google directly when Cloudflare is not configured' do
    allow(client).to receive(:recognize).and_return(
      'results' => [{ 'languageCode' => 'zh-CN', 'alternatives' => [{ 'transcript' => '你好' }] }]
    )
    allow(Rails.logger).to receive(:info)
    allow(Rails.logger).to receive(:error)

    processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg')

    expect(client).to have_received(:recognize)
    expect(Rails.logger).to have_received(:info).with(/not configured/).once
    expect(Rails.logger).not_to have_received(:error)
    expect(message.reload.content_attributes).to include(
      'transcription' => '你好',
      'transcription_status' => 'completed',
      'transcription_provider' => 'google'
    )
  end

  it 'marks the transcription failed when both Cloudflare and Google fail' do
    allow(Integrations::CloudflareSpeech::Client).to receive(:new).and_return(cloudflare_client)
    allow(cloudflare_client).to receive(:recognize)
      .and_raise(Integrations::CloudflareSpeech::Client::ApiError, 'Cloudflare failed')
    allow(client).to receive(:recognize).and_raise(Integrations::GoogleSpeech::Client::ApiError, 'Google failed')
    allow(Rails.logger).to receive(:error)

    expect { processor.transcribe(message, 'ogg-bytes', content_type: 'audio/ogg') }.not_to raise_error

    expect(message.reload.content_attributes).to include('transcription_status' => 'failed')
    expect(message.content_attributes['transcription']).to be_nil
    expect(message.content_attributes['transcription_provider']).to be_nil
  end
end
