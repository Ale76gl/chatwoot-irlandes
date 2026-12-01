require 'rails_helper'

RSpec.describe Conversations::IndexMessagePreloader do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:another) { create(:conversation, account: account) }

  def add_message(convo, type, timestamp)
    create(:message, account: convo.account, inbox: convo.inbox,
                     conversation: convo, message_type: type, created_at: timestamp)
  end

  it 'preserves the existing last-message, incoming, non-activity and unread semantics' do
    t = Time.zone.now
    add_message(conversation, :incoming, t - 6.minutes)
    add_message(conversation, :outgoing, t - 4.minutes)
    add_message(conversation, :incoming, t - 2.minutes)
    add_message(conversation, :activity, t - 1.minute)
    conversation.update_column(:agent_last_seen_at, t - 5.minutes)
    add_message(another, :incoming, t - 3.minutes)
    rows = [conversation.reload, another.reload]
    expected = rows.to_h do |row|
      [
        row.id,
        {
          latest: row.messages.where(account_id: row.account_id)
                     .reorder(created_at: :desc, id: :desc).first&.id,
          non_activity: row.messages.where(account_id: row.account_id)
                           .non_activity_messages.first&.id,
          incoming: row.last_incoming_message&.id,
          unread: row.unread_incoming_messages.count
        }
      ]
    end

    result = described_class.new(rows).call

    rows.each do |row|
      summary = result.fetch(row.id)
      expect(summary[:last_message]&.id).to eq(expected[row.id][:latest])
      expect(summary[:last_non_activity_message]&.id).to eq(expected[row.id][:non_activity])
      expect(summary[:last_incoming_message]&.id).to eq(expected[row.id][:incoming])
      expect(summary[:unread_count]).to eq(expected[row.id][:unread])
      expect(row.last_incoming_message).to equal(summary[:last_incoming_message])
      expect(row.index_preloaded_unread_count).to eq(summary[:unread_count])
      expect(summary[:last_message].conversation).to equal(row)
    end
  end

  it 'never retrieves a message outside the requested account' do
    other_account = create(:account)
    other_conversation = create(:conversation, account: other_account)
    add_message(conversation, :incoming, 1.minute.ago)
    expect { described_class.new([conversation, other_conversation]).call }
      .to raise_error(ArgumentError, 'Mixed account conversations')
  end

  it 'uses a bounded number of database queries for an entire page' do
    now = Time.zone.now
    rows = Array.new(6) { create(:conversation, account: account) }
    rows.each { |row| add_message(row, :incoming, now - 1.minute) }
    count = 0
    subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') do |_name, _start, _finish, _id, payload|
      count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached]
    end
    begin
      expect(described_class.new(rows).call.size).to eq(6)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
    expect(count).to be <= 15
  end

  it 'returns an empty map without querying messages' do
    expect(described_class.new([]).call).to eq({})
  end
end
