class Captain::DocumentPolicy < ApplicationPolicy
  def index?
    true
  end

  def show?
    true
  end

  def drilldown?
    true
  end

  def create?
    @account_user.administrator?
  end

  def sync?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end
end
