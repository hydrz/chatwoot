class Whatsapp::LinkedDevice::MessagesUpdateHandler
  STATUS_MAP = { 2 => 'sent', 3 => 'delivered', 4 => 'read', 5 => 'read' }.freeze

  def initialize(inbox:, payload:)
    @inbox = inbox
    @payload = payload
  end

  def perform
    extract_updates.each do |update|
      process_update(update)
    end
  end

  private

  def extract_updates
    data = @payload[:data]
    data = { 'updates' => @payload[:updates] } if data.blank? && @payload[:updates].present?
    list = updates_list(data)
    Array(list).filter_map { |item| item.to_h.with_indifferent_access if item.is_a?(Hash) }
  end

  def updates_list(data)
    if data.is_a?(Array)
      data
    elsif data.is_a?(Hash) && data[:updates].present?
      data[:updates]
    elsif data.is_a?(Hash) && data[:key].present?
      [data]
    else
      []
    end
  end

  def process_update(update)
    key = update[:key].is_a?(Hash) ? update[:key].with_indifferent_access : ActiveSupport::HashWithIndifferentAccess.new
    source_id = key[:id]
    status = update.dig(:update, :status)
    status = update[:status] if status.nil?
    mapped_status = STATUS_MAP[status.to_i]
    if source_id.blank? || mapped_status.blank?
      log_ignored("messages.update key=#{source_id} status=#{status}")
      return
    end

    message = @inbox.messages.find_by(source_id: source_id.to_s)
    return if message.blank?

    Messages::StatusUpdateService.new(message, mapped_status).perform
  end

  def log_ignored(reason)
    Rails.logger.info("[WHATSAPP_LINKED_DEVICE] Ignored #{reason}")
  end
end
