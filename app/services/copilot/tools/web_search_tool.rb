require 'httparty'

class Copilot::Tools::WebSearchTool < RubyLLM::Tool
  ENDPOINT = 'https://api.search.brave.com/res/v1/web/search'.freeze
  TIMEOUT = 10
  MAX_RESULTS = 5

  description 'Search the web for current information using Brave Search'
  parameters type: 'object',
             required: %w[query],
             properties: {
               query: { type: 'string', description: 'The search query' }
             }

  def initialize(api_key:, tracker: nil)
    @api_key = api_key
    @tracker = tracker
    super()
  end

  def name
    'web_search'
  end

  def execute(query:)
    @tracker&.record_tool_call(name, { 'query' => query })
    results = fetch_results(query)
    return "No web results found for: #{query}" if results.empty?

    format_results(results)
  rescue StandardError => e
    "Web search failed: #{e.message}"
  end

  private

  def fetch_results(query)
    response = HTTParty.get(
      ENDPOINT,
      query: { q: query },
      headers: { 'Accept' => 'application/json', 'X-Subscription-Token' => @api_key },
      timeout: TIMEOUT
    )
    return [] unless response.success?

    parsed = JSON.parse(response.body.to_s)
    Array(parsed.dig('web', 'results')).first(MAX_RESULTS)
  rescue JSON::ParserError
    []
  end

  def format_results(results)
    results.filter_map do |result|
      title = result['title'].to_s.strip
      url = result['url'].to_s.strip
      next if title.blank? && url.blank?

      description = result['description'].to_s.strip
      ["Web result:", "Title: #{title}", "URL: #{url}", "Description: #{description}"].join("\n")
    end.join("\n\n")
  end
end
