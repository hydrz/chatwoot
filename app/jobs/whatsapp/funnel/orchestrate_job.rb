class Whatsapp::Funnel::OrchestrateJob < ApplicationJob
  queue_as :default

  FIRST_MESSAGE_LIMIT = 500
  PDF_DOWNLOAD_TIMEOUT = 10
  CATALOG_FILENAME = 'amivalis-research-peptide-catalog.pdf'.freeze
  CATALOG_CONTENT_TYPE = 'application/pdf'.freeze

  IDENTITY_QUESTION = 'Could you please share your institution or laboratory name and intended research application ' \
                      'so we can best assist your inquiry?'.freeze

  NOTICES = [
    'Notice 1 of 3 — Research Use Only. All materials supplied by Amivalis are research-use-only reagents. ' \
    'They are not drugs, food, cosmetics, or dietary supplements.',
    'Notice 2 of 3 — Not for human or animal use. Our materials must not be used for human or animal therapeutic, ' \
    'diagnostic, or consumption purposes of any kind.',
    'Notice 3 of 3 — Age requirement. Orders are accepted only from qualified research institutions and laboratories, ' \
    'and purchasers must be 21 or older.'
  ].freeze

  CATALOG_PDF_MESSAGE = 'Our current catalog (PDF) — research materials, specifications and documentation.'.freeze
  CATALOG_LINK_TEMPLATE = 'Here is your dedicated Amivalis catalog link with full specifications and pricing (valid for 30 days): %<url>s'.freeze

  def perform(message_id)
    unless Whatsapp::Funnel::Config.enabled?
      Rails.logger.warn('[WHATSAPP_FUNNEL] Skipping orchestrate job: AMIVALIS_FUNNEL_SERVICE_KEY is not configured')
      return
    end

    @message = Message.find_by(id: message_id)
    return if @message.blank?

    @conversation = @message.conversation
    @ref_code = Whatsapp::Funnel::RefCode.extract(@message.content)
    return unless claim_funnel!

    execute_steps
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP_FUNNEL] Unexpected error for message #{message_id}: #{e.class} - #{e.message}")
  end

  private

  def execute_steps
    @client = Whatsapp::Funnel::PlatformClient.new
    @failed_step = nil
    @pdf_error = nil

    customer_id = run_intake
    send_notices
    send_catalog_pdf
    send_catalog_link(customer_id)

    update_funnel_attributes('wa_funnel_stage' => 'completed') if @failed_step.nil?
  end

  def claim_funnel!
    claimed = false
    @conversation.with_lock do
      attrs = @conversation.additional_attributes || {}
      next if attrs['wa_funnel_stage'].present?

      updates = {
        'wa_funnel_stage' => 'started',
        'wa_funnel_started_at' => Time.current.iso8601
      }
      updates['wa_funnel_ref_code'] = @ref_code if @ref_code.present?
      @conversation.update!(additional_attributes: attrs.merge(updates))
      claimed = true
    end
    claimed
  end

  def run_intake
    contact = @conversation.contact
    response = @client.intake(
      phone: contact.phone_number,
      chatwoot_conversation_id: @conversation.id,
      chatwoot_contact_id: contact.id,
      ref_code: @ref_code,
      campaign: nil,
      first_message: @message.content&.slice(0, FIRST_MESSAGE_LIMIT)
    )
    response.to_h.with_indifferent_access[:customerId]
  rescue StandardError => e
    record_failure('intake', e)
    nil
  end

  def send_notices
    send_outgoing_message(IDENTITY_QUESTION)
    notice_ids = NOTICES.map { |notice| send_outgoing_message(notice).id }
    @client.record_step(
      chatwoot_conversation_id: @conversation.id,
      step: 'notices_sent',
      payload: { messageIds: notice_ids }
    )
  rescue StandardError => e
    record_failure('notices', e)
  end

  # A failed PDF download or send must not fail the funnel: the catalog link
  # still goes out and the error is annotated on the link_sent step instead.
  def send_catalog_pdf
    pdf_bytes = download_catalog_pdf
    pdf_message = send_pdf_message(pdf_bytes)
    @client.record_step(
      chatwoot_conversation_id: @conversation.id,
      step: 'pdf_sent',
      payload: { messageId: pdf_message.id }
    )
  rescue StandardError => e
    @pdf_error = "#{e.class}: #{e.message}"
    Rails.logger.error("[WHATSAPP_FUNNEL] Catalog PDF step failed for conversation #{@conversation.id}: #{@pdf_error}")
  end

  def send_catalog_link(customer_id)
    response = @client.issue_link_token(customer_id: customer_id, ref_code: @ref_code, campaign: nil)
    data = response.to_h.with_indifferent_access
    url = data[:url]
    raise Whatsapp::Funnel::PlatformError, 'Catalog link URL missing from platform response' if url.blank?

    send_outgoing_message(format(CATALOG_LINK_TEMPLATE, url: url))
    @client.record_step(
      chatwoot_conversation_id: @conversation.id,
      step: 'link_sent',
      payload: link_step_payload(data)
    )
  rescue StandardError => e
    record_failure('link', e)
  end

  def link_step_payload(data)
    payload = { sentAt: Time.current.iso8601 }
    payload[:linkTokenId] = data[:linkTokenId] if data[:linkTokenId].present?
    payload[:pdf_error] = @pdf_error if @pdf_error.present?
    payload
  end

  def download_catalog_pdf
    response = HTTParty.get(Whatsapp::Funnel::Config.catalog_pdf_url, timeout: PDF_DOWNLOAD_TIMEOUT)
    unless response.success? && response.body.to_s.bytesize.positive?
      raise Whatsapp::Funnel::PlatformError.new(
        "Catalog PDF download failed with status #{response.code}",
        status: response.code
      )
    end

    response.body
  end

  def send_pdf_message(pdf_bytes)
    tempfile = Tempfile.new(['amivalis-catalog', '.pdf'])
    tempfile.binmode
    tempfile.write(pdf_bytes)
    tempfile.rewind

    uploaded_file = ActionDispatch::Http::UploadedFile.new(
      tempfile: tempfile,
      filename: CATALOG_FILENAME,
      type: CATALOG_CONTENT_TYPE
    )
    params = { content: CATALOG_PDF_MESSAGE, private: false, attachments: [uploaded_file] }
    Messages::MessageBuilder.new(nil, @conversation.reload, params).perform
  ensure
    tempfile&.close!
  end

  def send_outgoing_message(content)
    params = { content: content, private: false }
    Messages::MessageBuilder.new(nil, @conversation.reload, params).perform
  end

  def record_failure(step, error)
    @failed_step = step
    Rails.logger.error("[WHATSAPP_FUNNEL] Step #{step} failed for conversation #{@conversation.id}: #{error.class} - #{error.message}")
    add_private_note("WhatsApp funnel failed at step #{step}: #{error.class} - #{error.message}")
    update_funnel_attributes('wa_funnel_stage' => "failed:#{step}")
  rescue StandardError => e
    Rails.logger.error("[WHATSAPP_FUNNEL] Failed recording error for conversation #{@conversation.id}: #{e.class} - #{e.message}")
  end

  def add_private_note(content)
    params = { content: content, private: true }
    Messages::MessageBuilder.new(nil, @conversation.reload, params).perform
  end

  def update_funnel_attributes(attributes)
    @conversation.reload
    merged = (@conversation.additional_attributes || {}).merge(attributes)
    @conversation.update!(additional_attributes: merged)
  end
end
