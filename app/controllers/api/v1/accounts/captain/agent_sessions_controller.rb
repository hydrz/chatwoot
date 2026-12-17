class Api::V1::Accounts::Captain::AgentSessionsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Captain::AgentSession) }

  def show
    @session = find_session
    raise ActiveRecord::RecordNotFound if @session.blank?

    render json: session_payload(@session)
  end

  private

  def find_session
    Current.account.captain_agent_sessions.find_by(result_type: 'Message', result_id: params[:id]) ||
      Current.account.captain_agent_sessions.find_by(id: params[:id])
  end

  def session_payload(session)
    session_identity_payload(session)
      .merge(session_run_payload(session))
      .merge(session_knowledge_payload(session))
  end

  def session_identity_payload(session)
    {
      id: session.id,
      session_type: session.session_type,
      account_id: session.account_id,
      assistant_id: session.assistant_id,
      user_id: session.user_id,
      llm_model: session.llm_model,
      credits_consumed: session.credits_consumed,
      final_action: session.final_action,
      result: result_payload(session),
      created_at: session.created_at.to_i,
      updated_at: session.updated_at.to_i
    }
  end

  def session_run_payload(session)
    {
      faq_ids: session.faq_ids,
      used_faq_ids: session.used_faq_ids,
      document_ids: session.document_ids,
      cited_document_ids: session.cited_document_ids,
      scenario_ids: session.scenario_ids,
      run_context: Array(session.run_context)
    }
  end

  def session_knowledge_payload(session)
    {
      citations: citations_payload(session),
      used_faqs: used_faqs_payload(session),
      scenarios: scenarios_payload(session)
    }
  end

  def citations_payload(session)
    ids = Array(session.cited_document_ids)
    documents = Captain::Document.where(account_id: session.account_id, id: ids).index_by(&:id)
    ids.filter_map do |id|
      document = documents[id]
      next unless document

      {
        id: document.id,
        title: document.name.presence || document.external_link,
        link: document.external_link
      }
    end
  end

  def used_faqs_payload(session)
    ids = Array(session.used_faq_ids).presence || Array(session.faq_ids)
    faqs = Captain::AssistantResponse.where(account_id: session.account_id, id: ids).index_by(&:id)
    ids.filter_map do |id|
      faq = faqs[id]
      next unless faq

      { id: faq.id, title: faq.question, question: faq.question, answer: faq.answer }
    end
  end

  def scenarios_payload(session)
    ids = Array(session.scenario_ids)
    scenarios = Captain::Scenario.where(account_id: session.account_id, id: ids).index_by(&:id)
    ids.filter_map do |id|
      scenario = scenarios[id]
      { id: scenario.id, title: scenario.title } if scenario
    end
  end

  def result_payload(session)
    return if session.result.blank?

    { type: session.result_type, id: session.result_id }
  end
end
