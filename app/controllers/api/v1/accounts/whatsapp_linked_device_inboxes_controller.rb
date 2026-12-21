class Api::V1::Accounts::WhatsappLinkedDeviceInboxesController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :fetch_linked_device_inbox, only: [:connection, :reconnect, :disconnect]

  def create
    inbox = create_linked_device_inbox
    qr_base64 = fetch_qr_base64(inbox.channel)
    render json: created_response(inbox, qr_base64), status: :created
  rescue ArgumentError, ActiveRecord::RecordInvalid, Whatsapp::Gateway::ClientError => e
    cleanup_inbox(inbox)
    handle_error(e)
  end

  def connection
    response = gateway_client.connection_state(gateway_instance(@inbox.channel))
    sync_connection(extract_state(response))
    channel = @inbox.channel.reload
    state = channel.provider_connection.to_h['state']
    qr_base64 = state == 'open' ? nil : fetch_qr_base64(channel)
    render json: connection_response(channel, state, qr_base64)
  rescue Whatsapp::Gateway::ClientError => e
    handle_error(e)
  end

  def reconnect
    gateway_client.restart_instance(gateway_instance(@inbox.channel))
    qr_base64 = fetch_qr_base64(@inbox.channel)
    state = @inbox.channel.provider_connection.to_h['state']
    render json: connection_response(@inbox.channel, state, qr_base64)
  rescue Whatsapp::Gateway::ClientError => e
    handle_error(e)
  end

  def disconnect
    gateway_client.logout_instance(gateway_instance(@inbox.channel))
    update_provider_connection('state' => 'disconnected')
    render json: { state: 'disconnected' }
  rescue Whatsapp::Gateway::ClientError => e
    handle_error(e)
  end

  private

  def create_linked_device_inbox
    Whatsapp::LinkedDevice::ChannelCreationService.new(
      account: Current.account,
      name: params.require(:name),
      user: Current.user
    ).perform
  end

  def fetch_linked_device_inbox
    @inbox = Current.account.inboxes.find(params[:id])
    channel = @inbox.channel
    return if channel.is_a?(Channel::Whatsapp) && channel.linked_device?

    raise ActiveRecord::RecordNotFound
  end

  def gateway_client
    @gateway_client ||= Whatsapp::Gateway::Client.new
  end

  def gateway_instance(channel)
    instance = channel.provider_connection.to_h['gateway_instance'].presence
    raise Whatsapp::Gateway::ClientError, 'WhatsApp gateway instance is not configured' if instance.blank?

    instance
  end

  def fetch_qr_base64(channel)
    response = gateway_client.fetch_qr(gateway_instance(channel))
    return response if response.is_a?(String)

    payload = response.is_a?(Hash) ? response.with_indifferent_access : {}
    payload[:base64].presence
  end

  def extract_state(response)
    payload = response.is_a?(Hash) ? response.with_indifferent_access : {}
    (payload.dig(:instance, :state).presence || payload[:state]).to_s
  end

  def sync_connection(state)
    Whatsapp::LinkedDevice::ConnectionUpdateHandler.new(inbox: @inbox, data: { state: state }).perform
  end

  def update_provider_connection(attributes)
    channel = @inbox.channel
    connection = channel.provider_connection.to_h.merge(attributes)
    channel.update!(provider_connection: connection)
  end

  def created_response(inbox, qr_base64)
    {
      id: inbox.id,
      name: inbox.name,
      state: inbox.channel.provider_connection.to_h['state'],
      qr_base64: qr_base64
    }
  end

  def connection_response(channel, state, qr_base64)
    connection = channel.provider_connection.to_h
    phone_number = connection['phone_number'].presence || channel.phone_number
    {
      state: state,
      phone_number: phone_number,
      qr_base64: qr_base64
    }
  end

  def cleanup_inbox(inbox)
    return unless inbox&.persisted?

    inbox.destroy!
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP_LINKED_DEVICE] Cleanup failed for inbox #{inbox.id}: #{e.message}")
  end

  def handle_error(error)
    Rails.logger.error("[WHATSAPP_LINKED_DEVICE] API request failed: #{error.class}: #{error.message}")
    render json: { error: error.message.to_s.presence || 'WhatsApp gateway request failed' }, status: :unprocessable_entity
  end
end
