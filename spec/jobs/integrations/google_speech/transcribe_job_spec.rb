require 'rails_helper'

RSpec.describe Integrations::GoogleSpeech::TranscribeJob do
  let(:account) { create(:account) }
  let(:hook) { create(:integrations_hook, :google_translate, account: account) }
  let(:message) do
    create(:message, account: account, content: nil, message_type: :incoming).tap do |record|
      record.attachments.create!(
        account: account,
        file_type: :audio,
        file: { io: StringIO.new('ogg-bytes'), filename: 'voice.ogg', content_type: 'audio/ogg' }
      )
    end
  end
  let(:processor) { instance_double(Integrations::GoogleSpeech::ProcessorService, transcribe: true) }

  before do
    allow(Integrations::GoogleTranslate::CredentialsValidator).to receive(:valid?).and_return(true)
    allow(Integrations::GoogleSpeech::ProcessorService).to receive(:new).with(hook: hook).and_return(processor)
  end

  it 'downloads the audio attachment and hands it to the processor' do
    described_class.perform_now(message.id, hook.id)

    expect(processor).to have_received(:transcribe).with(message, 'ogg-bytes', content_type: 'audio/ogg')
  end

  it 'skips a message that already has a transcription' do
    message.update!(content_attributes: { 'transcription' => 'Hola' })

    described_class.perform_now(message.id, hook.id)

    expect(processor).not_to have_received(:transcribe)
  end

  it 'skips a message whose transcription is already completed' do
    message.update!(content_attributes: { 'transcription_status' => 'completed' })

    described_class.perform_now(message.id, hook.id)

    expect(processor).not_to have_received(:transcribe)
  end

  it 'skips messages with content or without an audio attachment' do
    message.update!(content: 'Texto')
    described_class.perform_now(message.id, hook.id)

    expect(processor).not_to have_received(:transcribe)
  end
end
