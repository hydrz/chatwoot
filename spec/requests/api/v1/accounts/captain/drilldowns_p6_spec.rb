require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Captain::DrilldownsP6', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'returns paginated FAQs for a document drilldown' do
    document = create(:captain_document, assistant: assistant, account: account, skip_processing: true)
    responses = create_list(:captain_assistant_response, 2, assistant: assistant, account: account,
                                                            documentable: document)

    get "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}/drilldown",
        params: { page: 1 }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:meta]).to include(current_page: 1, total_count: 2, conversation_count: 0)
    expect(json_response[:payload].map { |item| item[:id] }).to match_array(responses.map(&:id))
    expect(json_response[:payload].first).to include(:question, :answer, :status, :document_id)

    get "/api/v1/accounts/#{account.id}/captain/documents/#{document.id}/drilldown",
        params: { page: 2 }, headers: agent.create_new_auth_token, as: :json

    expect(json_response[:meta]).to include(current_page: 2, total_count: 2)
    expect(json_response[:payload]).to eq([])
  end

  it 'returns paginated observations for a FAQ suggestion drilldown' do
    suggestion = create(:captain_faq_suggestion, assistant: assistant, account: account)
    conversation = create(:conversation, account: account)
    observation = create(:captain_faq_observation, conversation: conversation, account: account,
                                                   faq_suggestion: suggestion, status: :attached)

    get "/api/v1/accounts/#{account.id}/captain/faq_suggestions/#{suggestion.id}/drilldown",
        params: { page: 1 }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(json_response[:meta]).to eq(current_page: 1, total_count: 1)
    expect(json_response[:payload].first).to include(
      id: observation.id, conversation_id: conversation.id, status: 'attached'
    )
    expect(json_response[:payload].first.dig(:conversation, :display_id)).to eq(conversation.display_id)
  end
end
