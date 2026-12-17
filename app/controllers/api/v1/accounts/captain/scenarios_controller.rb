class Api::V1::Accounts::Captain::ScenariosController < Api::V1::Accounts::BaseController
  PER_PAGE = 25

  before_action -> { check_authorization(Captain::Scenario) }
  before_action :set_assistant
  before_action :set_scenario, only: [:show, :update, :destroy]

  def index
    scope = filtered_scenarios
    page = current_page
    scenarios = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE).to_a

    render json: {
      payload: scenarios.map { |scenario| scenario_payload(scenario) },
      meta: { total_count: scope.count, page: page }
    }
  end

  def show
    render json: scenario_payload(@scenario)
  end

  def create
    scenario = @assistant.scenarios.new(scenario_params)
    scenario.account = Current.account
    scenario.save!
    render json: scenario_payload(scenario)
  end

  def update
    @scenario.update!(scenario_params)
    render json: scenario_payload(@scenario)
  end

  def destroy
    @scenario.destroy!
    head :no_content
  end

  def tool_suggestions
    suggestions = Captain::ScenarioToolSuggestionService.new(
      assistant: @assistant,
      instruction: params[:instruction]
    ).perform
    render json: {
      suggestions: suggestions,
      tool_ids: suggestions.map { |suggestion| suggestion[:tool_id] }
    }
  end

  private

  def set_assistant
    @assistant = Current.account.captain_assistants.find(params[:assistant_id])
  end

  def set_scenario
    @scenario = @assistant.scenarios.find(params[:id])
  end

  def filtered_scenarios
    scope = @assistant.scenarios.ordered
    search_term = params[:searchKey].presence || params[:search].presence
    return scope if search_term.blank?

    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(search_term.to_s.downcase)}%"
    table = Captain::Scenario.arel_table
    scope.where(
      table[:title].lower.matches(pattern)
           .or(table[:description].lower.matches(pattern))
           .or(table[:instruction].lower.matches(pattern))
    )
  end

  def current_page
    page = params[:page].to_i
    page.positive? ? page : 1
  end

  def scenario_params
    params.require(:scenario).permit(:title, :description, :instruction, :enabled, tools: [])
  end

  def scenario_payload(scenario)
    {
      id: scenario.id,
      account_id: scenario.account_id,
      assistant_id: scenario.assistant_id,
      title: scenario.title,
      description: scenario.description,
      instruction: scenario.instruction,
      tools: Array(scenario.tools),
      enabled: scenario.enabled,
      created_at: scenario.created_at.to_i,
      updated_at: scenario.updated_at.to_i
    }
  end
end
