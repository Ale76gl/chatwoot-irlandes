class AutomationRules::ActionService < ActionService
  include AutomationRules::IrlandesMacroExecution
  def initialize(rule, account, conversation, message: nil)
    super(conversation)
    @trigger_message = message
    @rule = rule
    @account = account
    Current.executed_by = rule
  end

  def perform
    @rule.actions.each do |action|
      @conversation.reload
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

  def send_attachment(blob_ids)
    return if conversation_a_tweet?

    blobs = @rule.files.blobs.where(id: blob_ids)

    return if blobs.blank?

    params = { content: nil, private: false, attachments: blobs, content_attributes: { automation_rule_id: @rule.id } }
    Messages::MessageBuilder.new(nil, @conversation, params).perform
  end

  # Scoped, idempotent Irlandes field update.
  def update_custom_field(params)
    return unless params.is_a?(Array) && params.size == 3
    scope, key, raw = params.map(&:to_s)
    return unless %w[conversation_attribute contact_attribute].include?(scope)
    return if key.blank? || raw.size > 2000

    model = scope == 'conversation_attribute' ? 0 : 1
    definition = @account.custom_attribute_definitions.find_by(attribute_model: model, attribute_key: key)
    return unless definition

    value = case definition.attribute_display_type.to_s
            when 'number' then Float(raw, exception: false)
            when 'checkbox' then { 'true' => true, 'false' => false }[raw.downcase]
            when 'list' then Array(definition.attribute_values).include?(raw) ? raw : nil
            when 'date' then (Date.iso8601(raw) rescue nil)
            else raw
            end
    return if value.nil?

    target = model.zero? ? @conversation : @conversation.contact
    return unless target && target.account_id == @account.id
    target.with_lock do
      current = target.custom_attributes || {}
      updated = current.merge(key => value)
      target.update!(custom_attributes: updated) if updated != current
    end
  end

  # Irlandes: preserve all unrelated Kanban fields and make repeated moves no-ops.
  def move_pipeline_stage(params)
    return unless params.is_a?(Array) && params.size == 2

    pipeline, stage = params.map { |value| value.to_s.strip }
    return if pipeline.blank? || stage.blank?

    definitions = @account.custom_attribute_definitions
                          .where(attribute_key: %w[pipeline_comercial etapa_comercial], attribute_model: 0)
                          .index_by(&:attribute_key)
    return unless definitions.keys.sort == %w[etapa_comercial pipeline_comercial].sort
    return unless Array(definitions['pipeline_comercial'].attribute_values).include?(pipeline)
    return unless Array(definitions['etapa_comercial'].attribute_values).include?(stage)

    @conversation.with_lock do
      current = @conversation.custom_attributes || {}
      next_attributes = current.merge('pipeline_comercial' => pipeline, 'etapa_comercial' => stage)
      @conversation.update!(custom_attributes: next_attributes) if next_attributes != current
    end
  end

  # Irlandes: persist the first *incoming text* of this conversation into
  # the contact attribute primer_mensaje, without ever replacing an existing value.
  # This intentionally does not create a reply, a note or another conversation.
  def save_first_incoming_message(params)
    return unless @rule.event_name == 'message_created'
    return unless params.is_a?(Array) && %w[if_empty overwrite].include?(params.first.to_s)
    overwrite = params.first.to_s == 'overwrite'
    # Irlandes: rules #11/#20 only act on the FIRST incoming message of the conversation.
    # Never backfill the field from a later message, even when it is empty.
    if @rule.id.in?([11, 20])
      return unless @trigger_message&.incoming? && !@trigger_message.private?
      first_incoming_id = @conversation.messages.incoming.where(private: false).order(:created_at, :id).limit(1).pick(:id)
      return unless first_incoming_id == @trigger_message.id
    end
    return unless @account.custom_attribute_definitions.exists?(
      attribute_key: 'primer_mensaje', attribute_model: 1
    )

    incoming_messages = @conversation.messages.incoming
                                     .where(private: false)
                                     .where.not(content: [nil, ''])
    first_message = overwrite ? incoming_messages.order(created_at: :desc, id: :desc).first :
                                incoming_messages.order(:created_at, :id).first
    return if first_message.blank?

    text = first_message.content.to_s.strip
    return if text.blank?

    contact = @conversation.contact
    return if contact.blank?

    contact.with_lock do
      current = contact.custom_attributes || {}
      existing = current['primer_mensaje'].to_s.strip
      contact.update!(custom_attributes: current.merge('primer_mensaje' => text)) if overwrite || existing.blank?
    end
  end

  def send_webhook_event(webhook_url)
    payload = @conversation.webhook_data.merge(event: "automation_event.#{@rule.event_name}")
    WebhookJob.perform_later(webhook_url[0], payload)
  end

  def send_message(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: false, content_attributes: { automation_rule_id: @rule.id } }
    Messages::MessageBuilder.new(nil, @conversation, params).perform
  end

  def add_private_note(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: true, content_attributes: { automation_rule_id: @rule.id } }
    Messages::MessageBuilder.new(nil, @conversation.reload, params).perform
  end

  def send_email_to_team(params)
    teams = Team.where(id: params[0][:team_ids])

    teams.each do |team|
      break unless @account.within_email_rate_limit?

      TeamNotifications::AutomationNotificationMailer.conversation_creation(@conversation, team, params[0][:message])&.deliver_now
      @account.increment_email_sent_count
    end
  end
end
