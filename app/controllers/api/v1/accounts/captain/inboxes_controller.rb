class Api::V1::Accounts::Captain::InboxesController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::Assistant) }
  before_action :set_assistant

  def index
    inboxes = @assistant.inboxes.order(:id).to_a
    render json: {
      payload: inboxes.map { |inbox| inbox_payload(inbox) },
      meta: { total_count: inboxes.size, page: 1 }
    }
  end

  def create
    inbox = Current.account.inboxes.find(inbox_params[:inbox_id])
    captain_inbox = @assistant.captain_inboxes.create!(inbox: inbox)
    render json: inbox_payload(captain_inbox.inbox)
  end

  def destroy
    captain_inbox = @assistant.captain_inboxes.find_by!(inbox_id: params[:inbox_id])
    captain_inbox.destroy!
    head :no_content
  end

  private

  def set_assistant
    @assistant = Current.account.captain_assistants.find(params[:assistant_id])
  end

  def inbox_params
    params.require(:inbox).permit(:inbox_id)
  end

  def inbox_payload(inbox)
    channel = inbox.channel
    {
      id: inbox.id,
      name: inbox.name,
      channel_id: inbox.channel_id,
      channel_type: inbox.channel_type,
      account_id: inbox.account_id,
      avatar_url: inbox.avatar_url,
      medium: inbox.twilio? ? channel.try(:medium) : nil,
      phone_number: channel.try(:phone_number),
      messaging_service_sid: channel.try(:messaging_service_sid),
      email: inbox.email? ? channel.try(:email) : nil,
      voice_enabled: channel.respond_to?(:voice_enabled?) ? channel.voice_enabled? : false
    }
  end
end
