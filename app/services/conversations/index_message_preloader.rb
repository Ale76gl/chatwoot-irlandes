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

    messages = Message.unscoped.where(account_id: account_id, conversation_id: @conversations.map(&:id))
    ids = build_message_id_maps(messages)
    objects = load_messages(ids, account_id)
    unread = unread_counts(messages)

    @conversations.to_h { |conversation| [conversation.id, summary_for(conversation, ids, objects, unread)] }
  end

  private

  def build_message_id_maps(messages)
    {
      latest: latest_message_ids(messages),
      non_activity: latest_message_ids(messages.where.not(message_type: Message.message_types.fetch('activity'))),
      incoming: latest_message_ids(messages.where(message_type: Message.message_types.fetch('incoming')))
    }
  end

  def load_messages(ids, account_id)
    message_ids = ids.values.flat_map(&:values).compact.uniq
    Message.where(id: message_ids, account_id: account_id)
           .includes(:sender, attachments: { file_attachment: :blob }).index_by(&:id)
  end

  def summary_for(conversation, ids, objects, unread)
    latest = objects[ids[:latest][conversation.id]]
    non_activity = objects[ids[:non_activity][conversation.id]]
    incoming = objects[ids[:incoming][conversation.id]]
    count = [unread.fetch(conversation.id, 0).to_i, 10].min

    conversation.instance_variable_set(:@index_preloaded_unread_count, count)
    conversation.instance_variable_set(:@index_preloaded_last_incoming_message, incoming)
    [latest, non_activity, incoming].compact.each do |message|
      message.association(:conversation).target = conversation
      message.association(:conversation).loaded!
    end
    { last_message: latest, last_non_activity_message: non_activity, unread_count: count, last_incoming_message: incoming }
  end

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
