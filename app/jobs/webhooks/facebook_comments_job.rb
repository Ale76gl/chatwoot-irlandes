# frozen_string_literal: true

# Meta 'feed' webhook changes -> existing Facebook comments API inbox.
# Only add-comment events are imported; replies/edits/deletes are not misread.
class Webhooks::FacebookCommentsJob < ApplicationJob
  queue_as :default

  def perform(page_id:, change:)
    value = (change.with_indifferent_access[:value] || {}).with_indifferent_access
    return unless change.with_indifferent_access[:field] == 'feed'
    return unless value[:item].to_s == 'comment' && value[:verb].to_s == 'add'

    page_id = page_id.to_s
    author_id = (value[:sender_id].presence || value.dig(:from, :id)).to_s.strip
    author_name = (value[:sender_name].presence || value.dig(:from, :name)).to_s.strip
    comment_id = value[:comment_id].to_s.strip
    post_id = value[:post_id].to_s.strip
    content = value[:message].to_s.strip
    return if [page_id, author_id, comment_id, post_id, content].any?(&:blank?)
    return if author_id == page_id # Ignore comments authored by the business itself.

    channel = Channel::FacebookPage.find_by(page_id: page_id)
    return if channel.blank?

    inbox = channel.account.inboxes.find_by(
      name: 'Comentarios Facebook – Irlandes_ok',
      channel_type: 'Channel::Api',
      id: 15
    )
    unless inbox
      Rails.logger.warn('Facebook comments API inbox unavailable')
      return
    end

    created_message = nil
    inbox.with_lock do
      next if Message.exists?(inbox_id: inbox.id, source_id: comment_id)

      contact_inbox = ContactInbox.find_by(inbox_id: inbox.id, source_id: author_id)
      unless contact_inbox
        contact = channel.account.contacts.create!(
          name: author_name.presence || "Facebook #{author_id.last(5)}"
        )
        contact_inbox = ContactInbox.create!(contact: contact, inbox: inbox, source_id: author_id)
      end

      thread = inbox.conversations.where(contact_inbox_id: contact_inbox.id)
                    .where("additional_attributes ->> 'meta_comment_thread_id' = ?", post_id)
                    .order(created_at: :desc).first
      thread ||= Conversation.create!(
        account: channel.account,
        inbox: inbox,
        contact: contact_inbox.contact,
        contact_inbox: contact_inbox,
        status: :open,
        additional_attributes: {
          'meta_comment_provider' => 'facebook',
          'meta_comment_thread_id' => post_id
        },
        custom_attributes: {
          'pipeline_comercial' => 'RR. SS.',
          'etapa_comercial' => 'Facebook Comentario'
        }
      )

      message = Message.create!(
        account: channel.account,
        inbox: inbox,
        conversation: thread,
        sender: contact_inbox.contact,
        message_type: :incoming,
        content: content,
        source_id: comment_id,
        content_attributes: {
          'meta_comment_provider' => 'facebook',
          'meta_comment_id' => comment_id,
          'meta_thread_id' => post_id,
          'media_permalink' => value.dig(:post, :permalink_url).to_s.presence,
          'publication_caption' => value.dig(:post, :message).to_s.presence,
          'meta_parent_id' => value[:parent_id].to_s.presence
        }.compact
      )

      created_message = message
      Rails.logger.info(
        "Facebook comment ingested inbox=#{inbox.id} conversation=#{thread.id} message=#{message.id}"
      )
    end

    if created_message
      SocialComments::PublicationMediaService.new(
        message: created_message, provider: 'facebook', publication_id: post_id
      ).facebook!(channel: channel)
    end
  end
end
