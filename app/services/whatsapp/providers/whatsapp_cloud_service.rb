class Whatsapp::Providers::WhatsappCloudService < Whatsapp::Providers::BaseService
  def send_message(phone_number, message)
    @message = message

    if irlandes_macro_media_buttons_message?(message)
      send_irlandes_macro_media_buttons_message(phone_number, message)
    elsif irlandes_media_buttons_message?(message)
      send_irlandes_media_buttons_message(phone_number, message)
    elsif message.attachments.present?
      send_attachment_message(phone_number, message)
    elsif message.content_type == 'input_select'
      send_interactive_text_message(phone_number, message)
    else
      send_text_message(phone_number, message)
    end
  end

  # Macro media/reply buttons must be one interactive Cloud API payload.
  # Legacy Typebot and message flows remain unchanged behind their own gate.
  def irlandes_macro_media_buttons_message?(message)
    attrs = message.content_attributes || {}
    attrs['irlandes_macro_interactive'] == true && attrs['automation_source'] == 'irlandes_macro' &&
      ENV.fetch('IRLANDES_INTERACTIVE_MACROS_ENABLED', 'false') == 'true' &&
      message.content_type == 'input_select' && message.attachments.length == 1 &&
      (message.attachments.first.image? || message.attachments.first.video?)
  end

  def send_irlandes_macro_media_buttons_message(phone_number, message)
    items = Array(message.content_attributes['items'])
    raise ArgumentError, 'Invalid macro interactive button count' unless items.length.between?(1, 3)
    raise ArgumentError, 'Invalid macro interactive buttons' unless items.all? do |item|
      item.is_a?(Hash) && item['title'].to_s.length.between?(1, 20) &&
        item['value'].to_s.length.between?(1, 256)
    end

    body = message.outgoing_content.to_s
    raise ArgumentError, 'Invalid macro interactive body' unless body.length.between?(1, 1024)

    attachment = message.attachments.first
    type = attachment.image? ? 'image' : 'video'
    media = Whatsapp::MediaUploadService.new(whatsapp_channel, attachment).perform || { 'link' => attachment.download_url }
    interactive = {
      type: 'button', header: { type: type, type.to_sym => media }, body: { text: body },
      action: { buttons: items.map { |item|
        { type: 'reply', reply: { id: item['value'], title: item['title'] } }
      } }
    }
    response = HTTParty.post("#{phone_id_path('v24.0')}/messages", headers: api_headers,
                             body: { messaging_product: 'whatsapp', **recipient_params(phone_number),
                                     type: 'interactive', interactive: interactive }.to_json)
    process_response(response, message)
  end

  # Irlandes: preserve Typebot video + text + reply buttons as ONE WhatsApp interactive message.
  # The production workflow can send this format only for n8n-owned Julian conversations.
  def irlandes_media_buttons_message?(message)
    attrs = message.content_attributes || {}
    allowed_pilot = message.conversation_id == 964 && attrs['automation_source'] == 'irlandes_n8n_modular_964'
    conversation_attrs = message.conversation.custom_attributes || {}
    allowed_julian = message.account_id == 1 && message.inbox_id == 21 &&
      conversation_attrs['pipeline_comercial'] == 'WhatsApp Julián' && conversation_attrs['irlandes_engine'] == 'n8n' &&
      attrs['automation_source'] == 'irlandes_n8n_modular_prod'
    (allowed_pilot || allowed_julian) &&
      attrs['irlandes_media_buttons'] == true && message.content_type == 'input_select' &&
      message.attachments.first&.video?
  end

  def send_irlandes_media_buttons_message(phone_number, message)
    items = Array(message.content_attributes['items']).first(3)
    raise ArgumentError, 'Invalid Typebot buttons' if items.empty? || items.any? do |item|
      title = item['title'].to_s
      value = item['value'].to_s
      title.empty? || title.length > 20 || value.empty? || value.length > 256
    end

    body_text = message.outgoing_content.to_s
    raise ArgumentError, 'Invalid Typebot body' if body_text.empty? || body_text.length > 1024

    attachment = message.attachments.first
    media = Whatsapp::MediaUploadService.new(whatsapp_channel, attachment).perform || { 'link' => attachment.download_url }
    interactive = {
      type: 'button',
      header: { type: 'video', video: media },
      body: { text: body_text },
      action: { buttons: items.map { |item|
        { type: 'reply', reply: { id: item['value'].to_s, title: item['title'].to_s } }
      } }
    }
    response = HTTParty.post(
      "#{phone_id_path('v24.0')}/messages",
      headers: api_headers,
      body: { messaging_product: 'whatsapp', **recipient_params(phone_number),
              type: 'interactive', interactive: interactive }.to_json
    )
    process_response(response, message)
  end

  def send_typing_indicator(message_id)
    return false if message_id.blank?

    response = HTTParty.post(
      "#{phone_id_path}/messages",
      headers: api_headers,
      body: {
        messaging_product: 'whatsapp',
        status: 'read',
        message_id: message_id,
        typing_indicator: { type: 'text' }
      }.to_json
    )

    Rails.logger.warn("[WHATSAPP] typing indicator failed: #{response.code} #{response.body}") unless response.success?
    response.success?
  end

  def send_template(phone_number, template_info, message)
    template_body = template_body_parameters(template_info)

    request_body = {
      messaging_product: 'whatsapp',
      recipient_type: 'individual', # Only individual messages supported (not group messages)
      # BSUID -> `recipient`; phone number -> `to` (see recipient_params in the base provider).
      **recipient_params(phone_number),
      type: 'template',
      template: template_body
    }

    response = HTTParty.post(
      "#{phone_id_path}/messages",
      headers: api_headers,
      body: request_body.to_json
    )

    process_response(response, message)
  end

  def sync_templates
    # ensuring that channels with wrong provider config wouldn't keep trying to sync templates
    whatsapp_channel.mark_message_templates_updated
    return if (templates = fetch_whatsapp_templates).blank?

    # update_columns skips touch, so bump the cache key ourselves; only if templates changed
    whatsapp_channel.account.update_cache_key('inbox') if templates != whatsapp_channel.message_templates
    # rubocop:disable Rails/SkipsModelValidations
    whatsapp_channel.update_columns(message_templates: templates, message_templates_last_updated: Time.current)
    # rubocop:enable Rails/SkipsModelValidations
  end

  def fetch_whatsapp_templates(after: nil)
    options = { headers: { 'Authorization' => "Bearer #{whatsapp_channel.template_access_token}" } }
    options[:query] = { after: after } if after.present?
    response = HTTParty.get("#{business_account_path}/message_templates", options)
    unless response.success?
      Rails.logger.warn "[WHATSAPP] Template sync failed for account #{whatsapp_channel.account_id} " \
                        "inbox #{whatsapp_channel.inbox&.id}: #{response.code} #{error_message(response)}"
      return []
    end

    next_cursor = response.dig('paging', 'cursors', 'after')

    return response['data'] + fetch_whatsapp_templates(after: next_cursor) if next_cursor.present?

    response['data']
  end

  def validate_provider_config?
    config = whatsapp_channel.provider_config
    response = HTTParty.get("#{business_account_path}/message_templates?access_token=#{config['api_key']}")
    return log_transfer_failure('waba_or_token_check', response) unless response.success?
    # The templates check only proves the WABA/token pair, so verify the phone_number_id belongs to this WABA when it changes.
    return true unless whatsapp_channel.provider_config_changed?

    phone_response = HTTParty.get("#{business_account_path}/phone_numbers?fields=id&limit=100&access_token=#{config['api_key']}")
    ids = phone_response.parsed_response.is_a?(Hash) ? Array(phone_response.parsed_response['data']) : []
    return true if phone_response.success? && ids.any? { |number| number['id'] == config['phone_number_id'].to_s }

    log_transfer_failure('phone_number_id_check', phone_response)
  end

  def api_headers
    { 'Authorization' => "Bearer #{whatsapp_channel.provider_config['api_key']}", 'Content-Type' => 'application/json' }
  end

  def create_csat_template(template_config)
    csat_template_service.create_template(template_config)
  end

  def delete_csat_template(template_name = nil)
    template_name ||= CsatTemplateNameService.csat_template_name(whatsapp_channel.inbox.id)
    csat_template_service.delete_template(template_name)
  end

  def get_template_status(template_name)
    csat_template_service.get_template_status(template_name)
  end

  def media_url(media_id)
    "#{api_base_path}/v13.0/#{media_id}"
  end

  private

  # Only saves dropping the embedded_signup source marker are transfer attempts; creation/rotation failures are setup errors. Returns false.
  def log_transfer_failure(check, response)
    return false unless whatsapp_channel.embedded_to_manual_transfer_pending?

    error_message = response.parsed_response.is_a?(Hash) ? response.parsed_response.dig('error', 'message') : nil
    Rails.logger.warn("[WHATSAPP_EMBEDDED_TO_MANUAL] failure account_id=#{whatsapp_channel.account_id} channel_id=#{whatsapp_channel.id} " \
                      "check=#{check} http_status=#{response.code} meta_error=#{error_message}")
    false
  end

  def csat_template_service
    @csat_template_service ||= Whatsapp::CsatTemplateService.new(whatsapp_channel)
  end

  def api_base_path
    ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')
  end

  # TODO: See if we can unify the API versions and for both paths and make it consistent with out facebook app API versions
  def phone_id_path(version = 'v13.0')
    "#{api_base_path}/#{version}/#{whatsapp_channel.provider_config['phone_number_id']}"
  end

  def business_account_path
    "#{api_base_path}/v14.0/#{whatsapp_channel.provider_config['business_account_id']}"
  end

  def send_text_message(phone_number, message)
    response = HTTParty.post(
      "#{phone_id_path}/messages",
      headers: api_headers,
      body: {
        messaging_product: 'whatsapp',
        context: whatsapp_reply_context(message),
        **recipient_params(phone_number),
        text: { body: message.outgoing_content },
        type: 'text'
      }.to_json
    )

    process_response(response, message)
  end

  def send_attachment_message(phone_number, message)
    attachment = message.attachments.first
    normalize_opus_content_type(attachment)
    type = %w[image audio video].include?(attachment.file_type) ? attachment.file_type : 'document'
    type_content = build_attachment_content(type, attachment, message)
    response = HTTParty.post(
      "#{phone_id_path('v24.0')}/messages",
      headers: api_headers,
      body: {
        :messaging_product => 'whatsapp',
        :context => whatsapp_reply_context(message),
        **recipient_params(phone_number),
        'type' => type,
        type.to_s => type_content
      }.to_json
    )

    process_response(response, message)
  end

  def error_message(response)
    # https://developers.facebook.com/docs/whatsapp/cloud-api/support/error-codes/#sample-response
    response.parsed_response.dig('error', 'message') if response.parsed_response.is_a?(Hash)
  end

  def voice_message?(type, attachment)
    type == 'audio' && attachment.meta&.dig('is_voice_message') && attachment.file.content_type == 'audio/ogg'
  end

  # Marcel gem may re-detect OGG/Opus files as audio/opus after ActiveStorage
  # blob attachment, but WhatsApp Cloud API requires audio/ogg content type
  # for voice messages. Normalize so the download URL serves the correct
  # Content-Type header. No-op when the frontend already uploads as audio/ogg.
  def normalize_opus_content_type(attachment)
    return unless attachment.file.attached?

    blob = attachment.file.blob
    return unless blob.content_type == 'audio/opus'

    return if blob.update(content_type: 'audio/ogg')

    Rails.logger.error("Failed to normalize blob #{blob.id} content_type from audio/opus to audio/ogg")
  end

  def build_attachment_content(type, attachment, message)
    # Referencing uploaded media by id avoids Meta's fwdproxy download, which is rate limited per ASN (error 131053).
    type_content = Whatsapp::MediaUploadService.new(whatsapp_channel, attachment).perform || { 'link' => attachment.download_url }
    type_content['caption'] = message.outgoing_content unless %w[audio sticker].include?(type)
    type_content['filename'] = attachment.file.filename if type == 'document'
    type_content['voice'] = true if voice_message?(type, attachment)
    type_content
  end

  def template_body_parameters(template_info)
    template_body = {
      name: template_info[:name],
      language: {
        policy: 'deterministic',
        code: template_info[:lang_code]
      }
    }

    # Enhanced template parameters structure
    # Note: Legacy format support (simple parameter arrays) has been removed
    # in favor of the enhanced component-based structure that supports
    # headers, buttons, and authentication templates.
    #
    # Expected payload format from frontend:
    # {
    #   processed_params: {
    #     body: { '1': 'John', '2': '123 Main St' },
    #     header: {
    #       media_url: 'https://...',
    #       media_type: 'image',
    #       media_name: 'filename.pdf' # Optional, for document templates only
    #     },
    #     buttons: [{ type: 'url', parameter: 'otp123456' }]
    #   }
    # }
    # This gets transformed into WhatsApp API component format:
    # [
    #   { type: 'body', parameters: [...] },
    #   { type: 'header', parameters: [...] },
    #   { type: 'button', sub_type: 'url', parameters: [...] }
    # ]
    template_body[:components] = template_info[:parameters] || []

    template_body
  end

  def whatsapp_reply_context(message)
    reply_to = message.content_attributes[:in_reply_to_external_id]
    return nil if reply_to.blank?

    {
      message_id: reply_to
    }
  end

  def normalized_cta_url(cta)
    url = (cta['url'] || cta[:url]).to_s
    url
  end

  def send_interactive_text_message(phone_number, message)
    cta = message.content_attributes['cta_url'] || message.content_attributes[:cta_url]
    payload = if cta.present?
                {
                  type: 'cta_url',
                  body: { text: message.outgoing_content },
                  action: {
                    name: 'cta_url',
                    parameters: {
                      display_text: cta['display_text'] || cta[:display_text] || 'Ver catálogo',
                      url: normalized_cta_url(cta)
                    }
                  }
                }
              else
                create_payload_based_on_items(message)
              end

    response = HTTParty.post(
      "#{phone_id_path}/messages",
      headers: api_headers,
      body: {
        messaging_product: 'whatsapp',
        **recipient_params(phone_number),
        interactive: payload,
        type: 'interactive'
      }.to_json
    )

    process_response(response, message)
  end
end

Whatsapp::Providers::WhatsappCloudService.prepend_mod_with('Whatsapp::Providers::WhatsappCloudService')
