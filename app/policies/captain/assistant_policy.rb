class Captain::AssistantPolicy < ApplicationPolicy
  def index?
    true
  end

  def show?
    true
  end

  def tools?
    true
  end

  def faq_stats?
    true
  end

  def playground?
    true
  end

  def metrics?
    true
  end

  def summary?
    true
  end

  def drilldown?
    true
  end

  def overview?
    true
  end

  def overview_summary?
    true
  end

  def resolution_flow?
    true
  end

  def resolution_trend?
    true
  end

  def create?
    @account_user.administrator?
  end

  def update?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end
end
