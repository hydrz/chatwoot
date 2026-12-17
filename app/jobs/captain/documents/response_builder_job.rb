class Captain::Documents::ResponseBuilderJob < ApplicationJob
  queue_as :default

  def perform(document)
    Captain::Documents::ResponseBuilderService.new(document).perform
  end
end
