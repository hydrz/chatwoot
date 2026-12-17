class Api::V1::Accounts::Captain::MessageReportsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::MessageReport) }

  def create
    message = Current.account.messages.find(report_params[:message_id])
    report = Current.account.captain_message_reports.new(
      conversation: message.conversation,
      message: message,
      user: Current.user,
      report_reason: report_params[:report_reason],
      description: report_params[:description]
    )
    report.save!
    render json: report_payload(report), status: :created
  end

  private

  def report_params
    source = params[:message_report].presence || params
    source.permit(:message_id, :report_reason, :description)
  end

  def report_payload(report)
    {
      id: report.id,
      account_id: report.account_id,
      conversation_id: report.conversation_id,
      message_id: report.message_id,
      user_id: report.user_id,
      report_reason: report.report_reason,
      description: report.description,
      created_at: report.created_at.to_i,
      updated_at: report.updated_at.to_i
    }
  end
end
