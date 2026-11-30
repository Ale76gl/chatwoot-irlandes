# A macro invoked from a message-created automation. Explicitly scoped to
# original inbound messages to prevent macro->outbound->rule recursion.
module AutomationRules::IrlandesMacroExecution
  private

  def execute_macro(parameters)
    return unless ENV.fetch('IRLANDES_AUTOMATION_MACROS_ENABLED', 'false') == 'true'
    return unless @rule.event_name == 'message_created'
    return unless @trigger_message&.incoming? && !@trigger_message.private?
    return unless @trigger_message.conversation_id == @conversation.id
    return unless @conversation.inbox.channel_type == 'Channel::Whatsapp'
    return unless @conversation.reload.can_reply?
    return unless parameters.is_a?(Array) && parameters.size == 1

    id = Integer(parameters.first, exception: false)
    return unless id && id.positive?

    macro = @account.macros.global.find_by(id: id)
    return unless macro && macro.created_by && @account.users.exists?(id: macro.created_by_id)
    return if macro.actions.any? { |action| action['action_name'] == 'execute_macro' }

    # A macro is explicitly selected by the account admin's automation and
    # executed with its original author. Personal macros are not eligible.
    # Claim the message/rule/macro tuple before the first side effect. If an
    # automation job is retried after an uncertain send, fail closed rather
    # than sending the macro twice. Unavailable Redis fails without sending.
    claim = "irlandes:automation_macro:#{@account.id}:#{@rule.id}:#{@trigger_message.id}:#{macro.id}"
    return unless Redis::Alfred.set(claim, '1', nx: true, ex: 14.days.to_i)

    Macros::ExecutionService.new(macro, @conversation, macro.created_by).perform
  end
end
