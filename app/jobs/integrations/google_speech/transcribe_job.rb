class Integrations::GoogleSpeech::TranscribeJob < ApplicationJob
  queue_as :medium

  def self.applicable?(message)
    message.incoming? && message.content.blank? && message.attachments.exists?(file_type: :audio)
  end

  def self.already_transcribed?(message)
    attributes = message.content_attributes.to_h
    attributes['transcription'].present? || attributes['transcription_status'] == 'completed'
  end

  def perform(message_id, hook_id)
    message = Message.find_by(id: message_id)
    hook = Integrations::Hook.find_by(id: hook_id)
    return unless transcribable?(message, hook)

    transcribe(message, hook)
  rescue StandardError => e
    Rails.logger.error("Google Speech transcription job failed for message #{message_id}: #{e.class}: #{e.message}")
    mark_failed(message) if message.present?
  end

  private

  def transcribable?(message, hook)
    return false if message.blank? || hook.blank? || hook.disabled?
    return false unless self.class.applicable?(message)

    !self.class.already_transcribed?(message)
  end

  def transcribe(message, hook)
    attachment = message.attachments.find_by(file_type: :audio)
    return unless attachment&.file&.attached?

    Integrations::GoogleSpeech::ProcessorService.new(hook: hook).transcribe(
      message,
      attachment.file.blob.open(&:read),
      content_type: attachment.file.blob.content_type
    )
  end

  def mark_failed(message)
    return if self.class.already_transcribed?(message)

    message.update!(content_attributes: message.content_attributes.to_h.merge('transcription_status' => 'failed'))
  rescue StandardError => e
    Rails.logger.error("Google Speech transcription status update failed for message #{message.id}: #{e.class}: #{e.message}")
  end
end
