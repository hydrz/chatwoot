class Api::V1::Accounts::Captain::McpServersController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::McpServer) }
  before_action :set_mcp_server, only: [:show, :update, :destroy, :live_tools, :approve_tool, :authorization_url]

  def index
    scope = Current.account.captain_mcp_servers.includes(:mcp_tools).order(created_at: :desc, id: :desc)
    scope = scope.where(assistant_id: params[:assistant_id]) if params[:assistant_id].present?
    servers = scope.to_a
    render json: {
      payload: servers.map { |server| presenter(server).present },
      meta: { total_count: servers.size }
    }
  end

  def show
    render json: presenter(@mcp_server).present
  end

  def create
    attrs = server_attributes
    assistant = resolve_assistant(params[:assistant_id] || attrs['assistant_id'])
    server = Current.account.captain_mcp_servers.new(attrs.except('assistant_id', 'code', 'tools'))
    server.assistant = assistant
    server.save!
    render json: presenter(server).present
  end

  def update
    attrs = server_attributes
    oauth_code = attrs.delete('code').presence || params[:code].presence
    tools = attrs.delete('tools')
    Captain::McpServerOAuthService.new(server: @mcp_server).exchange_code!(oauth_code, attrs) if oauth_code.present?
    @mcp_server.update!(attrs.except('assistant_id'))
    apply_tool_selections(@mcp_server, tools) if tools.is_a?(Array)
    render json: presenter(@mcp_server.reload).present
  rescue Captain::McpServerOAuthService::Error => e
    @mcp_server.update_column(:last_error, e.message)
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def destroy
    @mcp_server.destroy
    head :no_content
  end

  def discover
    result = Captain::McpServerDiscoveryService.new(account: Current.account, params: params.to_unsafe_h).perform
    render json: result
  rescue Captain::McpClient::UnauthorizedError
    render json: { error: I18n.t('captain.mcp_server.token_rejected') }, status: :unprocessable_entity
  rescue Captain::McpClient::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def live_tools
    raw_tools = Captain::McpClient.new(@mcp_server).list_tools
    @mcp_server.update!(last_error: nil, status: 'active') unless @mcp_server.status == 'active' && @mcp_server.last_error.nil?
    result = Captain::McpToolSynchronizer.new(server: @mcp_server).perform(raw_tools)
    render json: { payload: result[:payload], missing: result[:missing] }
  rescue Captain::McpClient::UnauthorizedError => e
    handle_live_tools_error(e, 'needs_credentials')
  rescue Captain::McpClient::Error => e
    handle_live_tools_error(e, 'error')
  end

  def approve_tool
    tool = @mcp_server.mcp_tools.find_by(name: params[:name].to_s)
    return render json: { error: 'Tool not found' }, status: :unprocessable_entity if tool.blank?

    digest = params[:digest].presence
    if digest.present? && tool.approved_digest != digest
      return render json: { error: 'Tool definition changed. Load the live tools and review again.' }, status: :unprocessable_entity
    end

    tool.update!(enabled: true, review_state: 'current')
    render json: presenter(@mcp_server.reload).present
  end

  def authorization_url
    render json: { url: Captain::McpServerOAuthService.new(server: @mcp_server).authorization_url }
  rescue Captain::McpServerOAuthService::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def presenter(server)
    Captain::McpServerPresenter.new(server: server)
  end

  def set_mcp_server
    @mcp_server = Current.account.captain_mcp_servers.find(params[:id])
  end

  def resolve_assistant(assistant_id)
    Current.account.captain_assistants.find_by(id: assistant_id)
  end

  def server_attributes
    Captain::McpServerAttributes.new(params: params).to_h
  end

  def apply_tool_selections(server, tools)
    selected_names = tools.filter_map { |tool| tool['name'].to_s.presence }
    tools.each do |selection|
      tool = server.mcp_tools.find_by(name: selection['name'].to_s)
      update_selected_tool(tool, selection) if tool
    end
    server.mcp_tools.where.not(name: selected_names).destroy_all
  end

  def update_selected_tool(tool, selection)
    updates = {}
    updates[:enabled] = ActiveModel::Type::Boolean.new.cast(selection['enabled']) if selection.key?('enabled')
    updates[:param_sources] = selection['param_sources'] if selection.key?('param_sources')
    updates[:settings] = selection['settings'] if selection.key?('settings')
    updates[:review_state] = 'current' if tool.review_state == 'pending' && updates[:enabled] != false
    tool.update!(updates) if updates.present?
  end

  def handle_live_tools_error(error, status)
    record_server_error(@mcp_server, error, status)
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def record_server_error(server, error, status)
    server.update!(last_error: error.message, status: status)
  rescue StandardError
    nil
  end
end
