class Whatsapp::Funnel::PlatformError < StandardError
  attr_reader :status, :body

  def initialize(message = nil, status: nil, body: nil)
    @status = status
    @body = body
    super(message)
  end
end
