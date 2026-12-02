# Pending Meta status webhook data when an outbound message has not yet been
# created (or its wamid has not yet been persisted) in Chatwoot.
# Store each distinct notification so a later message insert can reconcile it.
class Whatsapp::PendingStatusEvent < ApplicationRecord
  belongs_to :inbox

  MAX_SOURCE_ID = 250

  def self.remember(inbox:, status:)
    source_id = status[:id].to_s
    return if source_id.blank? || source_id.length > MAX_SOURCE_ID

    # Do not save arbitrary webhook extras or large payloads: only the status
    # information that can be reconciled after message creation.
    data = status.to_h.slice('id', 'status', 'timestamp', 'pricing', 'conversation', 'errors',
                             :id, :status, :timestamp, :pricing, :conversation, :errors).deep_stringify_keys
    digest = Digest::SHA256.hexdigest("#{inbox.id}:#{data.to_json}")
    create_or_find_by!(payload_digest: digest) do |event|
      event.inbox = inbox
      event.message_source_id = source_id
      event.status_payload = data
    end
  end

  def self.reconcile_for(message)
    return unless message.source_id.present? && message.inbox.channel_type == 'Channel::Whatsapp'

    where(inbox_id: message.inbox_id, message_source_id: message.source_id).order(:created_at, :id).find_each do |event|
      # The shared Cloud API status processor handles pricing, expiration and
      # monotonic sent/delivered/read transitions consistently.
      event.inbox.channel.provider == 'whatsapp_cloud' || next
      payload = { entry: [{ changes: [{ value: { statuses: [event.status_payload] } }] }] }.with_indifferent_access
      Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: event.inbox, params: payload).perform
      event.destroy!
    end
  end
end
