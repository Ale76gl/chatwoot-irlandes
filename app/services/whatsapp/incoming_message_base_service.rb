# Mostly modeled after the intial implementation of the service based on 360 Dialog
# https://docs.360dialog.com/whatsapp-api/whatsapp-api/media
# https://developers.facebook.com/docs/whatsapp/api/media/
class Whatsapp::IncomingMessageBaseService
  include ::Whatsapp::IncomingMessageServiceHelpers
  include ::Whatsapp::IncomingMessageIdentifierHelper
  include ::Whatsapp::IncomingContactMessageHandler

  pattr_initialize [:inbox!, :params!, :outgoing_echo, { locked_sender_id: nil }, { history_import: false }]

  def perform
    processed_params

    return process_statuses if processed_params.try(:[], :statuses).present?

    process_identity_change_messages
    return process_messages if messages_data.present?
  end

  # Returns messages array for both regular messages and echo events
  def messages_data
    return @messages_data if defined?(@messages_data)

    @processed_params&.dig(:messages) || @processed_params&.dig(:message_echoes)
  end

  private

  def process_messages
    # We don't support reactions & ephemeral message now, we need to skip processing the message
    # if the webhook event is a reaction or an ephermal message or an unsupported message.
    return if unprocessable_message_type?(message_type)

    # Multiple webhook events can be received for the same message due to
    # misconfigurations in the Meta business manager account.
    # We use an atomic Redis SET NX to prevent concurrent workers from both
    # processing the same message simultaneously.
    existing = find_message_by_source_id(messages_data.first[:id])
    if existing
      recover_unsupported_coexistence_message(existing)
      return
    end
    return unless lock_message_source_id!

    set_contact
    return unless @contact
    return if @contact.blocked? && !outgoing_echo

    ActiveRecord::Base.transaction do
      set_conversation
      create_messages
    end
  end

  # Meta Coexistence may deliver the same wamid first as unsupported (131060)
  # and then as a genuine CTWA text + referral. Do not let the placeholder or
  # the day-long Redis dedup key discard that later, useful message.
  # Updating the original row avoids a second conversation or message bubble.
  def recover_unsupported_coexistence_message(existing)
    return if outgoing_echo || !existing.incoming? || existing.inbox_id != inbox.id
    return unless %w[text button interactive].include?(message_type)

    payload = messages_data.first
    recovered_content = message_content(payload)
    return if recovered_content.blank?

    recovered = false
    existing.with_lock do
      next unless existing.content_attributes['is_unsupported'] == true

      @message = existing
      @conversation = existing.conversation
      process_in_reply_to(payload)
      recovered_attrs = message_content_attributes(payload).deep_stringify_keys
      existing.update!(
        content: recovered_content,
        content_attributes: existing.content_attributes.except('is_unsupported').merge(recovered_attrs)
      )
      persist_ctwa_referral(payload)
      recovered = true
    end

    return unless recovered

    # Agent bots, n8n and Chatwoot webhooks consume Events::Types::MESSAGE_CREATED rather than
    # MESSAGE_UPDATED. Emit once after committing the recovery, not on replays.
    Rails.configuration.dispatcher.dispatch(Events::Types::MESSAGE_CREATED, Time.zone.now, message: existing, performed_by: Current.executed_by)
    Rails.logger.info("WhatsApp coexistence message recovered: message_id=#{existing.id} inbox_id=#{inbox.id}")
  end

  def persist_ctwa_referral(message)
    return if outgoing_echo

    referral = message[:referral]&.to_h
    return unless referral.is_a?(Hash) && referral.present?

    mapping = { ctwa_clid: 'ctwa_clid', source_id: 'ctwa_source_id', source_url: 'ctwa_source_url',
                source_type: 'ctwa_source_type', headline: 'ctwa_headline' }
    current = @conversation.custom_attributes.to_h
    updated = current.dup
    mapping.each do |source_key, attribute_key|
      value = referral[source_key] || referral[source_key.to_s]
      next unless value.is_a?(String) && value.present?
      next if updated[attribute_key].present?

      updated[attribute_key] = value.first(2048)
    end
    @conversation.update!(custom_attributes: updated) if updated != current
  end

  def process_statuses
    Array(@processed_params[:statuses]).each do |status|
      next unless status[:id].present?

      existing = inbox.messages.find_by(source_id: status[:id])
      unless existing
        Whatsapp::PendingStatusEvent.remember(inbox: inbox, status: status)
        next
      end

      @message = existing
      update_whatsapp_identifiers_from_status(status)
      persist_meta_ctwa_expiration_from_status(status)
      update_message_with_status(@message, status)
    end
  rescue ArgumentError => e
    Rails.logger.error "Error while processing whatsapp status update #{e.message}"
  end

  # Meta can split the pricing marker and the expiry across distinct sent,
  # delivered and read notifications for the SAME WhatsApp message id. Persist
  # only explicit provider facts; never invent a seven-day expiry date.
  def persist_meta_ctwa_expiration_from_status(status)
    pricing = status[:pricing] || {}
    origin = status.dig(:conversation, :origin, :type).to_s
    fep = pricing[:type].to_s == 'free_entry_point' ||
          pricing[:category].to_s == 'referral_conversion' ||
          origin == 'referral_conversion'

    expiry_raw = status.dig(:conversation, :expiration_timestamp).to_s
    expiry = expiry_raw.to_i if expiry_raw.match?(/\A\d{10}\z/)
    expiry = nil unless expiry&.between?(1_577_836_800, 4_102_444_800)
    return unless fep || expiry

    @message.with_lock do
      attrs = @message.additional_attributes.to_h
      previous = attrs.fetch('whatsapp_ctwa_status_facts', {}).to_h
      facts = previous.dup
      facts['fep_confirmed'] = true if fep
      facts['expiration_timestamp'] = expiry_raw if expiry && expiry >= facts.fetch('expiration_timestamp', '0').to_i
      @message.update!(additional_attributes: attrs.merge('whatsapp_ctwa_status_facts' => facts)) if facts != previous

      next unless facts['fep_confirmed'] && facts['expiration_timestamp'].present?

      conversation = @message.conversation
      custom = conversation.custom_attributes.to_h
      next if custom['ctwa_meta_expiration_timestamp'].to_i >= facts['expiration_timestamp'].to_i

      conversation.update!(custom_attributes: custom.merge(
        'ctwa_meta_expiration_timestamp' => facts['expiration_timestamp'],
        'ctwa_meta_expiration_source' => 'whatsapp_status_webhook',
        'ctwa_meta_status_message_id' => status[:id].to_s,
        'ctwa_meta_free_entry_point' => true
      ))
    end
  end

  def update_message_with_status(message, status)
    external_error = if status[:status] == 'failed' && status[:errors].present?
                       error = status[:errors]&.first
                       "#{error[:code]}: #{error[:title]}"
                     end

    Messages::StatusUpdateService.new(message, status[:status], external_error).perform
  end

  def create_messages
    message = messages_data.first
    return create_unsupported_message(message) if message_type == 'unsupported'

    log_error(message) && return if error_webhook_event?(message)

    process_in_reply_to(message)

    message_type == 'contacts' ? create_contact_messages(message) : create_regular_message(message)
  end

  # WhatsApp delivers messages it cannot render (e.g. coexistence companion-device syncs that
  # fail with error 131060) as type: unsupported with no content. We still persist a placeholder
  # so the contact/conversation isn't created "headless" and agents know to check the WhatsApp app.
  def create_unsupported_message(message)
    log_error(message) if error_webhook_event?(message)
    process_in_reply_to(message)
    create_message(message, source_id: message[:id])
    @message.content = I18n.t('conversations.messages.whatsapp.unsupported_message')
    @message.content_attributes = @message.content_attributes.merge(is_unsupported: true)
    @message.save!
  end

  def create_regular_message(message)
    create_message(message, source_id: message[:id])
    attach_files
    attach_location if message_type == 'location'
    @message.save!
    persist_ctwa_referral(message)
  end

  def set_contact
    if outgoing_echo
      set_contact_from_echo
    else
      set_contact_from_message
    end
  end

  def set_conversation
    # Reuse is scoped to the contact inbox that resolved this message, never to the contact. A contact
    # can hold unrelated WhatsApp identities in the same inbox, either from coexistence or from a
    # dashboard merge, and a contact wide lookup cannot tell them apart: it would answer one identity
    # through another one's source id. The conversation opened under a previous identity stays where it
    # is and remains reachable under previous conversations.
    #
    # Only where an identifier can be replied to, though. 360Dialog always sends the destination in
    # `to` and has no way to address one, so anchoring a thread there would produce a conversation
    # nobody can answer. That provider keeps the contact wide reuse it had, which lands every message
    # on the phone backed thread it can actually reply through.
    conversations = addressable_identifiers? ? @contact_inbox.conversations : @contact.conversations.where(inbox_id: @inbox.id)
    # if lock to single conversation is disabled, we will create a new conversation if previous conversation is resolved
    @conversation = if @inbox.lock_to_single_conversation
                      conversations.last
                    else
                      conversations.where.not(status: :resolved).last
                    end
    return if @conversation

    @conversation = ::Conversation.create!(conversation_params)
  end

  def attach_files
    return if %w[text button interactive location contacts].include?(message_type)

    attachment_payload = messages_data.first[message_type.to_sym]
    @message.content ||= attachment_payload[:caption]

    attachment_file = download_attachment_file(attachment_payload)
    return if attachment_file.blank?

    @message.attachments.new(
      account_id: @message.account_id,
      file_type: file_content_type(message_type),
      file: {
        io: attachment_file,
        filename: attachment_file.original_filename,
        content_type: attachment_file.content_type
      }
    )
  end

  def attach_location
    location = messages_data.first['location']
    location_name = (location['name'] ? "#{location['name']}, #{location['address']}" : '').first(255)
    @message.attachments.new(
      account_id: @message.account_id,
      file_type: file_content_type(message_type),
      coordinates_lat: location['latitude'],
      coordinates_long: location['longitude'],
      fallback_title: location_name,
      external_url: location['url']
    )
  end

  def create_message(message, source_id: nil, content_attributes_source: message)
    @message = @conversation.messages.build(
      content: message_content(message),
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      message_type: outgoing_echo ? :outgoing : :incoming,
      # Set status to :delivered for echo messages to prevent SendReplyJob from trying to send them
      status: outgoing_echo ? :delivered : :sent,
      sender: outgoing_echo ? nil : @contact,
      source_id: (source_id || message[:id]).to_s,
      content_attributes: message_content_attributes(content_attributes_source)
    )
    @message.skip_history_callbacks = true if history_import
  end

  def message_content_attributes(message)
    content_attrs = outgoing_echo ? { external_echo: true } : {}
    content_attrs[:in_reply_to] = @in_reply_to_message_id if @in_reply_to_message_id.present?
    content_attrs[:in_reply_to_external_id] = @in_reply_to_external_id if @in_reply_to_external_id.present?
    referral_content_attrs = referral_attributes(message)
    content_attrs[:referral] = referral_content_attrs if referral_content_attrs.present?

    flow_response = message.dig(:interactive, :nfm_reply)
    if flow_response.present?
      content_attrs[:whatsapp_flow_response] = {
        name: flow_response[:name],
        body: flow_response[:body],
        response_json: parse_flow_response_json(flow_response[:response_json])
      }.compact
    end

    content_attrs
  end

  def update_contact_with_profile_name(contact_params)
    profile_name = contact_params.dig(:profile, :name)
    return if profile_name.blank?
    return if @contact.name == profile_name

    # Only update if current name exactly matches a phone number candidate
    return unless contact_name_matches_phone_number?

    @contact.update!(name: profile_name)
  end

  def contact_name_matches_phone_number?
    return false if (message_phone_number = whatsapp_phone_number(messages_data.first[:from])).blank?

    phone_number_candidates(message_phone_number).any? do |number|
      phone_number = "+#{number}"
      formatted_phone_number = TelephoneNumber.parse(phone_number).international_number
      @contact.name == phone_number || @contact.name == formatted_phone_number
    end
  end
end

Whatsapp::IncomingMessageBaseService.prepend_mod_with('Whatsapp::IncomingMessageBaseService')
