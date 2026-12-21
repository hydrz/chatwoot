require 'rails_helper'

RSpec.describe Whatsapp::LinkedDevice::MessageNormalizer do
  let(:remote_jid) { '447546309637@s.whatsapp.net' }

  def normalize_message(message, id: 'MSG-1')
    data = {
      key: { remoteJid: remote_jid, fromMe: false, id: id },
      pushName: 'Alice',
      message: message
    }
    described_class.new(data: data).normalize
  end

  describe '#normalize' do
    it 'normalizes ptvMessage as a video attachment' do
      result = normalize_message(
        {
          messageContextInfo: { deviceListMetadata: {} },
          ptvMessage: {
            caption: 'Round video',
            mimetype: 'video/mp4',
            fileName: 'note.mp4',
            url: 'https://media.test/ptv',
            mediaKey: 'media-key',
            fileLength: 1234
          },
          base64: 'AAAA'
        },
        id: 'BAE5-ptv-1'
      )

      message = result[:params][:messages].first
      expect(message[:type]).to eq('video')
      expect(message[:video]).to include(
        'caption' => 'Round video',
        'filename' => 'note.mp4',
        'mime_type' => 'video/mp4',
        'base64' => 'AAAA'
      )
      expect(message[:text]).to eq('body' => 'Round video')
    end

    it 'defaults ptvMessage mime type and filename to video defaults' do
      result = normalize_message({ ptvMessage: { caption: 'No metadata' } }, id: 'BAE5-ptv-2')

      message = result[:params][:messages].first
      expect(message[:type]).to eq('video')
      expect(message[:video]).to include(
        'filename' => 'video.mp4',
        'mime_type' => 'video/mp4'
      )
    end
  end
end
