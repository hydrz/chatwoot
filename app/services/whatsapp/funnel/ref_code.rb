module Whatsapp::Funnel::RefCode
  PATTERN = /\bREF:\s*([A-Za-z0-9][A-Za-z0-9_-]*)/i

  module_function

  def extract(text)
    return if text.blank?

    match = text.to_s.match(PATTERN)
    match&.[](1)
  end
end
