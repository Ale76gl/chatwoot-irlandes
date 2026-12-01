# Preloads summaries for the current conversation-list page, never full message
# histories. All scopes are account-bound; no writes or shared caches.
class Conversations::IndexMessagePreloader
  def initialize(conversations)
    @conversations = conversations.to_a
  end

  def call
    return {} if @conversations.empty?

    account_id = @conversations.first.account_id
    raise ArgumentError, 'Mixed account conversations' unless @conversations.all? { |item| item.account_id == account_id }

    ids = @conversations.map(&:id)
    messages = Message.unscoped.where(account_id: account_id, conversation_id: ids)
    latest_ids = latest_message_ids(messages)
    non_activity_ids = latest_message_ids(messages.where.not(message_type: Message.message_types.fetch('activity')))
    incoming_ids = latest_message_ids(messages.where(message_type: Message.message_types.fetch('incoming')))
    message_ids = (latest_ids.values + non_activity_ids.values + incoming_ids.values).compact.uniq
    objects = Message.where(id: message_ids, account_id: account_id)
                     .includes(:sender, attachments: { file_attachment: :blob })
                     .index_by(&:id)

    unread = unread_counts(messages)
    @conversations.index_with do |conversation|
      count = [unread.fetch(conversation.id, 0).to_i, 10].min
      conversation.instance_variable_set(:@index_preloaded_unread_count, count)
      last_incoming = objects[incoming_ids[conversation.id]]
      conversation.instance_variable_set(:@index_preloaded_last_incoming_message, last_incoming)
      [objects[latest_ids[conversation.id]], objects[non_activity_ids[conversation.id]]].compact.each do |message|
        message.association(:conversation).target = conversation
        message.association(:conversation).loaded!
      end
      if last_incoming
        last_incoming.association(:conversation).target = conversation
        last_incoming.association(:conversation).loaded!
      end
      {
        last_message: objects[latest_ids[conversation.id]],
        last_non_activity_message: objects[non_activity_ids[conversation.id]],
        unread_count: count,
        last_incoming_message: last_incoming
      }
    end.transform_keys(&:id)
  end

  private

  def latest_message_ids(scope)
    scope.select('DISTINCT ON (messages.conversation_id) messages.id, messages.conversation_id')
         .reorder(Arel.sql('messages.conversation_id, messages.created_at DESC, messages.id DESC'))
         .each_with_object({}) { |item, acc| acc[item.conversation_id] = item.id }
  end

  def unread_counts(messages)
    messages.joins(:conversation)
            .where(message_type: Message.message_types.fetch('incoming'))
            .where('conversations.agent_last_seen_at IS NULL OR messages.created_at > conversations.agent_last_seen_at')
            .group('messages.conversation_id').count
  end
end
