class Whatsapp::LinkedDevice::ChannelCreationService
  WEBHOOK_EVENTS = %w[MESSAGES_UPSERT MESSAGES_UPDATE CONNECTION_UPDATE].freeze
  INSTANCE_SUFFIX_LENGTH = 6
  INSTANCE_SUFFIX_CHARS = [*('a'..'z'), *('0'..'9')].freeze

  def initialize(account:, name:, user: nil)
    @account = account
    @name = name
    @user = user
  end

  def perform
    validate_configuration!

    channel = create_channel
    inbox = create_inbox(channel)
    add_inbox_member(inbox)
    configure_gateway(channel, inbox)
    inbox
  rescue StandardError
    cleanup_records(inbox, channel)
    raise
  end

  private

  def validate_configuration!
    raise ArgumentError, 'Account is required' if @account.blank?
    raise ArgumentError, 'Inbox name is required' if @name.blank?
    raise Whatsapp::Gateway::ClientError, 'not configured' unless Whatsapp::Gateway::Client.configured?
    raise ArgumentError, 'WHATSAPP_GATEWAY_WEBHOOK_BASE_URL or FRONTEND_URL is required' if webhook_base_url.blank?
  end

  def create_channel
    Channel::Whatsapp.create!(
      account: @account,
      provider: 'linked_device',
      phone_number: nil,
      provider_config: { 'webhook_secret' => SecureRandom.hex(16) },
      provider_connection: { 'state' => 'connecting' }
    )
  end

  def create_inbox(channel)
    Inbox.create!(account: @account, name: @name, channel: channel)
  end

  def add_inbox_member(inbox)
    InboxMember.find_or_create_by!(inbox: inbox, user: @user) if @user.present?
  end

  def configure_gateway(channel, inbox)
    instance_name = build_instance_name(inbox)
    client = Whatsapp::Gateway::Client.new
    client.create_instance(instance_name)
    channel.update!(provider_connection: channel.provider_connection.to_h.merge('gateway_instance' => instance_name))
    client.set_webhook(instance_name, webhook_url(channel), WEBHOOK_EVENTS, base64: true)
  end

  def build_instance_name(inbox)
    suffix = Array.new(INSTANCE_SUFFIX_LENGTH) { INSTANCE_SUFFIX_CHARS[SecureRandom.random_number(INSTANCE_SUFFIX_CHARS.size)] }.join
    "acct#{@account.id}-inbox#{inbox.id}-#{suffix}"
  end

  def webhook_url(channel)
    "#{webhook_base_url}/webhooks/whatsapp_linked_device/#{channel.provider_config['webhook_secret']}"
  end

  def webhook_base_url
    @webhook_base_url ||= begin
      base_url = ENV['WHATSAPP_GATEWAY_WEBHOOK_BASE_URL'].to_s.strip
      base_url = ENV['FRONTEND_URL'].to_s.strip if base_url.blank?
      base_url.sub(%r{/+\z}, '')
    end
  end

  def cleanup_records(inbox, channel)
    destroy_record(inbox)
    destroy_record(channel)
  end

  def destroy_record(record)
    return unless record&.persisted?

    record.destroy!
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP_LINKED_DEVICE] Cleanup failed for #{record.class.name} #{record.id}: #{e.message}")
  end
end
