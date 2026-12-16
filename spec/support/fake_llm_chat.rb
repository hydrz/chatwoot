class FakeLlmChat
  Response = Struct.new(:content)

  attr_accessor :reply_content, :on_ask, :model
  attr_reader :tools, :messages, :instructions, :temperature

  def initialize
    @tools = []
    @messages = []
  end

  def chat(model:, **)
    self.model = model
    self
  end

  def with_temperature(value)
    @temperature = value
    self
  end

  def with_thinking(**)
    self
  end

  def with_instructions(value)
    @instructions = value
    self
  end

  def with_tools(*tools)
    @tools = tools
    self
  end

  def add_message(role:, content:)
    @messages << { role: role, content: content }
  end

  def ask(content)
    on_ask&.call(self, content)
    Response.new(reply_content)
  end
end
