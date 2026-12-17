class Api::V1::Accounts::Captain::ToolsManifestsController < Api::V1::Accounts::BaseController
  before_action :authorize_manifest_action
  before_action :set_assistant, only: [:installed, :preview, :install, :uninstall]

  def installed
    render json: Captain::ToolsManifestService.installed_for(@assistant)
  end

  def preview
    result = service_for(params[:source].to_s).preview(assistant: @assistant, revision: params[:revision].presence)
    render json: result
  rescue Captain::ToolsManifestService::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def install
    service = service_for(params[:source].to_s)
    tools = service.install(
      assistant: @assistant,
      revision: params[:revision].presence,
      configuration: configuration_params
    )
    render json: { payload: tools.map { |tool| Captain::CustomToolPresenter.new(account: Current.account).present(tool) } }
  rescue Captain::ToolsManifestService::Error, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def uninstall
    service_for(params[:source].to_s).uninstall(assistant: @assistant)
    head :no_content
  rescue Captain::ToolsManifestService::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def authorize_manifest_action
    if action_name == 'installed'
      authorize Captain::CustomTool, :index?
    else
      authorize Captain::CustomTool, :create?
    end
  end

  def set_assistant
    @assistant = Current.account.captain_assistants.find(params[:assistant_id])
  end

  def service_for(source)
    Captain::ToolsManifestService.new(source: source)
  end

  def configuration_params
    raw = params[:configuration]
    return raw.to_unsafe_h if raw.respond_to?(:to_unsafe_h)
    return raw.to_h if raw.respond_to?(:to_h)

    {}
  end
end
