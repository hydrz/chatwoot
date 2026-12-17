class Api::V1::Accounts::Captain::CustomToolsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25
  MAX_TEST_BODY_LENGTH = 4_000

  before_action -> { check_authorization(Captain::CustomTool) }
  before_action :set_custom_tool, only: [:show, :update, :destroy]

  def index
    scope = filtered_tools
    page = current_page
    tools = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a
    presenter = Captain::CustomToolPresenter.new(account: Current.account)

    render json: {
      payload: tools.map { |tool| presenter.present(tool) },
      meta: index_meta(page)
    }
  end

  def show
    render json: presenter.present(@custom_tool)
  end

  def create
    assistant = assistant_from_params
    tool = Current.account.captain_custom_tools.new(custom_tool_params)
    tool.assistant = assistant if assistant.present?
    tool.save!
    render json: presenter.present(tool)
  end

  def update
    assistant = assistant_from_params if params.key?(:assistant_id)
    attrs = custom_tool_params
    tool = @custom_tool
    tool.assistant = assistant if params.key?(:assistant_id)
    tool.update!(attrs)
    render json: presenter.present(tool)
  end

  def destroy
    @custom_tool.destroy!
    head :no_content
  end

  def test
    tool = Captain::CustomTool.new(account: Current.account, assistant: assistant_from_params)
    tool.assign_attributes(custom_tool_params)
    parameters = test_parameters
    result = Captain::CustomToolHttpExecutor.new(tool: tool, parameters: parameters).perform
    render json: {
      status: result[:status],
      body: result[:body].to_s.truncate(MAX_TEST_BODY_LENGTH)
    }
  rescue StandardError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  def filtered_tools
    scope = Current.account.captain_custom_tools.order(updated_at: :desc, id: :desc)
    scope = scope.where(assistant_id: params[:assistant_id]) if params[:assistant_id].present?
    scope = filter_by_source(scope)
    scope = filter_by_search(scope)
    scope
  end

  def filter_by_source(scope)
    case params[:source].to_s
    when 'installed'
      scope.where.not(source_metadata: nil)
    when 'custom'
      scope.where(source_metadata: nil)
    else
      scope
    end
  end

  def filter_by_search(scope)
    search_term = params[:searchKey].presence || params[:search].presence
    return scope if search_term.blank?

    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(search_term.to_s.downcase)}%"
    table = Captain::CustomTool.arel_table
    scope.where(
      table[:title].lower.matches(pattern)
           .or(table[:slug].lower.matches(pattern))
           .or(table[:description].lower.matches(pattern))
    )
  end

  def index_meta(page)
    base_scope = Current.account.captain_custom_tools
    base_scope = base_scope.where(assistant_id: params[:assistant_id]) if params[:assistant_id].present?
    {
      total_count: filtered_tools.count,
      page: page,
      installed_count: base_scope.where.not(source_metadata: nil).count,
      custom_count: base_scope.where(source_metadata: nil).count
    }
  end

  def set_custom_tool
    @custom_tool = Current.account.captain_custom_tools.find(params[:id])
  end

  def assistant_from_params
    return if params[:assistant_id].blank?

    Current.account.captain_assistants.find(params[:assistant_id])
  end

  def current_page
    page = params[:page].to_i
    page.positive? ? page : 1
  end

  def custom_tool_params
    source = params[:custom_tool] || params
    attrs = source.permit(
      :title, :description, :slug, :http_method, :endpoint_url, :request_template, :response_template,
      :auth_type, :enabled
    ).to_h
    %w[auth_config headers settings source_metadata param_schema].each do |key|
      next unless source.respond_to?(:key?) && (source.key?(key) || source.key?(key.to_sym))

      attrs[key] = normalize_json_param(source[key])
    end
    attrs
  end

  def normalize_json_param(value)
    converted = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value
    return converted unless converted.is_a?(Array)

    converted.map do |item|
      item.respond_to?(:to_unsafe_h) ? item.to_unsafe_h : item
    end
  end

  def test_parameters
    raw = params[:parameters] || params[:test_parameters] || params[:test_params] || {}
    raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
  rescue StandardError
    {}
  end

  def presenter
    @presenter ||= Captain::CustomToolPresenter.new(account: Current.account)
  end
end
