module AccountCaptain
  extend ActiveSupport::Concern

  include AccountCaptainAutoResolve
  include AccountCaptainKnowledgeBase
end
