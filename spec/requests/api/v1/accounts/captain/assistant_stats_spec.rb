require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::AssistantStats', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:resolved_outcome) do
    conversation = create(:conversation, account: account, inbox: inbox)
    create(:conversation_outcome, account: account, assistant: assistant, conversation: conversation, inbox: inbox,
                                  started_at: 2.days.ago, resolved_at: 2.days.ago + 1.hour,
                                  first_captain_reply_at: 2.days.ago + 5.minutes, captain_reply_count: 2)
  end
  let!(:handoff_outcome) do
    conversation = create(:conversation, account: account, inbox: inbox)
    create(:conversation_outcome, account: account, assistant: assistant, conversation: conversation, inbox: inbox,
                                  started_at: 3.days.ago, handoff_at: 3.days.ago + 30.minutes,
                                  handoff_reason_category: 'missing_knowledge', captain_reply_count: 1)
  end
  let(:team_outcome) do
    conversation = create(:conversation, account: account, inbox: inbox)
    create(:conversation_outcome, account: account, assistant: assistant, conversation: conversation, inbox: inbox,
                                  started_at: 4.days.ago, resolved_at: 4.days.ago + 2.hours,
                                  first_human_reply_at: 4.days.ago + 1.hour, captain_reply_count: 1)
  end

  before do
    resolved_outcome
    team_outcome
  end

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  def get_stats(action, params = {})
    get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/stats/#{action}",
        params: params.merge(range: '7', timezone_offset: 0),
        headers: agent.create_new_auth_token, as: :json
  end

  it 'returns overview counts matching seeded outcomes', :aggregate_failures do
    get_stats('overview')

    expect(response).to have_http_status(:ok)
    expect(json_response.dig(:conversations_handled, :current)).to eq(3)
    expect(json_response.dig(:auto_resolution_rate, :current)).to eq(33.3)
    expect(json_response.dig(:autonomous_resolutions, :current)).to eq(1)
    expect(json_response.dig(:handoff_count, :current)).to eq(1)
    expect(json_response.dig(:handoff_rate, :current)).to eq(33.3)
    expect(json_response.dig(:conversation_depth, :current)).to eq(1.33)
    expect(json_response[:tracking_started_at]).to be_present
  end

  it 'returns resolution flow and handoff reasons' do
    get_stats('resolution_flow')

    expect(response).to have_http_status(:ok)
    expect(json_response[:handoff_distribution]).to contain_exactly(
      include(category: 'missing_knowledge', count: 1, percentage: 100.0)
    )
    expect(json_response.dig(:sankey, :links)).to include(
      include(source: 'conversations_handled', target: 'resolved_by_captain', value: 1),
      include(source: 'conversations_handled', target: 'handed_off', value: 1),
      include(source: 'handed_off', target: 'handoff_reason_missing_knowledge', value: 1)
    )
  end

  it 'returns daily trend buckets consistent with seeded outcomes' do
    get_stats('resolution_trend')

    expect(response).to have_http_status(:ok)
    buckets = json_response[:buckets]
    expect(buckets.sum { |bucket| bucket[:conversations_handled] }).to eq(3)
    expect(buckets.sum { |bucket| bucket[:resolved_by_captain] }).to eq(1)
    today_bucket = buckets.find { |bucket| bucket[:starts_on] == (3.days.ago.to_date.iso8601) }
    expect(today_bucket).to include(conversations_handled: 1, resolved_by_captain: 0)
  end

  it 'returns drilldown rows for a metric and handoff reason' do
    get_stats('drilldown', metric: 'conversations_handled')

    expect(response).to have_http_status(:ok)
    expect(json_response[:meta]).to include(total_count: 3, conversation_count: 3)
    expect(json_response[:payload].size).to eq(3)
    expect(json_response[:payload].first).to include(:episode_id, :episode_started_at, :conversation)

    get_stats('drilldown', metric: 'handoff_reason', reason: 'missing_knowledge')

    expect(json_response[:meta][:total_count]).to eq(1)
    expect(json_response[:payload].first[:conversation_id]).to eq(handoff_outcome.conversation_id)
  end

  it 'returns overview summary points' do
    summary_double = instance_double(Captain::OverviewSummaryService, perform: { message: 'Captain did well.' })
    allow(Captain::OverviewSummaryService).to receive(:new).and_return(summary_double)

    get_stats('overview_summary')

    expect(response).to have_http_status(:ok)
    expect(json_response[:points]).to eq(['Captain did well.'])
  end

  describe 'faq_stats' do
    it 'returns zeroed values when no session hits exist' do
      get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/faq_stats",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response).to include(
        documents: 0, faqs: 0, approved: 0, suggestions: 0, coverage: 0, total_hits: 0, hit_distribution: []
      )
    end

    it 'counts knowledge records and aggregates FAQ hits from agent sessions' do
      faq = create(:captain_assistant_response, assistant: assistant, account: account)
      create(:captain_document, assistant: assistant, account: account, skip_processing: true)
      create(:captain_faq_suggestion, assistant: assistant, account: account, status: :open)
      conversation = create(:conversation, account: account, inbox: inbox)
      create(:captain_agent_session, account: account, assistant: assistant, subject: conversation,
                                     used_faq_ids: [faq.id, faq.id], faq_ids: [faq.id])

      get "/api/v1/accounts/#{account.id}/captain/assistants/#{assistant.id}/faq_stats",
          headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(json_response).to include(
        documents: 1, faqs: 1, approved: 1, suggestions: 1, coverage: 50.0, total_hits: 2
      )
      expect(json_response[:hit_distribution].first).to include(faq_id: faq.id, hits: 2)
    end
  end
end
