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
       @macro.actions.any? { |action| %w[send_message send_attachment].include?(action.with_indifferent_access[:action_name]) } &&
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

    # File IDs are stored first, with an optional caption at the end.
    values = Array(blob_ids)
    requested_ids = values.select { |value| value.is_a?(Integer) || value.to_s.match?(/\A\d+\z/) }.map(&:to_i)
    blobs = @macro.files.blobs.where(id: requested_ids)
    return if blobs.blank?

    caption = values.last if values.last.is_a?(String) && !values.last.match?(/\A\d+\z/)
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

  def send_webhook_event(webhook_url)
    payload = @conversation.webhook_data.merge(event: 'macro.executed')
    WebhookJob.perform_later(webhook_url.first, payload)
  end
end

Macros::ExecutionService.include_mod_with('Macros::ExecutionService')
