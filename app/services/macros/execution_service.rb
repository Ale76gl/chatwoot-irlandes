class Macros::ExecutionService < ActionService
  def initialize(macro, conversation, user)
    super(conversation)
    @macro = macro
    @account = macro.account
    @user = user
    Current.user = user
  end

  def perform
    # Macros run asynchronously, bypassing the reply box. Do not create
    # free-form outbound messages when WhatsApp's service window is closed.
    if @conversation.inbox.channel_type == 'Channel::Whatsapp' &&
       @macro.actions.any? { |action| %w[send_message send_attachment send_interactive_message].include?(action.with_indifferent_access[:action_name]) } &&
       !@conversation.reload.can_reply?
      Rails.logger.warn("[Irlandes] WhatsApp macro blocked: closed 24-hour service window; conversation=#{@conversation.id}, macro=#{@macro.id}")
      return
    end

    @macro.actions.each do |action|
      action = action.with_indifferent_access
      begin
        send(action[:action_name], action[:action_params])
      rescue StandardError => e
        ChatwootExceptionTracker.new(e, account: @account).capture_exception
      end
    end
  ensure
    Current.reset
  end

  private

  def assign_agent(agent_ids)
    agent_ids = agent_ids.map { |id| id == 'self' ? @user.id : id }
    super(agent_ids)
  end

  def add_private_note(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: true }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_message(message)
    return if conversation_a_tweet?

    params = { content: interpolate_conversation_variables(message[0]), private: false }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_attachment(blob_ids)
    return if conversation_a_tweet?

    return unless @macro.files.attached?

    # Exclude the optional text from the list of ActiveStorage IDs.
    blobs = @macro.files.blobs.where(id: Array(blob_ids).first)

    return if blobs.blank?

    # Macro attachment actions accept [blob_id, optional_caption].
    # A caption is sent with the media in the same Chatwoot message.
    caption = blob_ids.is_a?(Array) ? blob_ids[1] : nil
    caption = interpolate_conversation_variables(caption.to_s.strip) if caption.is_a?(String)
    caption = nil unless caption.is_a?(String) && caption.present?
    params = { content: caption, private: false, attachments: blobs }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  # Resolve variables only at execution time, using the current conversation.
  def interpolate_conversation_variables(text)
    return text unless text.is_a?(String)

    resolved = text.gsub('{{conversation.id}}', @conversation.id.to_s)
    # WhatsApp accepts *bold*; combined *_bold italic_* around emoji
    # renders inconsistently in the mobile client. Normalize macro captions.
    resolved.gsub(/\*_([^\n*]+)_\*/) { |match| "*#{Regexp.last_match(1)}*" }
  end

  # An interactive message is always a single Chatwoot message, even with media.
  # Fail closed outside the WhatsApp service window. Its only attachment must
  # belong to the macro being executed, never another account's blob.
  def send_interactive_message(action_params)
    return unless @conversation.inbox.channel_type == 'Channel::Whatsapp'
    return unless @conversation.reload.can_reply?

    return unless ENV.fetch('IRLANDES_INTERACTIVE_MACROS_ENABLED', 'false') == 'true'

    payload = Macros::IrlandesInteractivePayload.new(Array(action_params).first)
    blobs = []
    if payload.media_blob_id.present?
      blob = @macro.files.blobs.find_by(id: payload.media_blob_id.to_i)
      raise ArgumentError, 'Macro media does not belong to macro' unless blob
      raise ArgumentError, 'Only image/video macro headers are supported' unless blob.content_type.start_with?('image/', 'video/')

      blobs = [blob]
    end
    attributes = { 'irlandes_macro_interactive' => true, 'automation_source' => 'irlandes_macro',
                   'macro_id' => @macro.id }
    if payload.mode == 'reply'
      attributes['items'] = payload.buttons
    else
      attributes['cta_url'] = payload.cta
    end
    params = { content: interpolate_conversation_variables(payload.body), private: false,
               content_type: 'input_select', content_attributes: attributes, attachments: blobs }
    Messages::MessageBuilder.new(@user, @conversation.reload, params).perform
  end

  def send_webhook_event(webhook_url)
    payload = @conversation.webhook_data.merge(event: 'macro.executed')
    WebhookJob.perform_later(webhook_url.first, payload)
  end
end

Macros::ExecutionService.include_mod_with('Macros::ExecutionService')
