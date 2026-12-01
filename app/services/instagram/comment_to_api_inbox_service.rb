# frozen_string_literal: true

# Ingest Instagram comment webhooks, already signature-verified by the Chatwoot
# Instagram controller, into the existing Irlandes API comments inbox.
# DM events remain handled by the normal Instagram message path.
require 'open-uri'
require 'stringio'

class Instagram::CommentToApiInboxService
  DESTINATION = 'Comentarios Instagram – irlandes.oficial'
  COMMENT_FIELDS = %w[comments live_comments].freeze

  def initialize(entry:, change:)
    @entry = entry.with_indifferent_access
    @change = change.with_indifferent_access
  end

  def perform
    return unless COMMENT_FIELDS.include?(@change[:field].to_s)

    value = (@change[:value] || {}).with_indifferent_access
    return unless value[:verb].blank? || value[:verb] == 'add'

    comment_id = value[:id].to_s.strip
    author_id = value.dig(:from, :id).to_s.strip
    author_name = value.dig(:from, :username).to_s.strip
    media_id = value.dig(:media, :id).to_s.strip
    content = value[:text].to_s.strip
    return if [comment_id, author_id, media_id, content].any?(&:blank?)

    # Never route comments from unrelated Instagram accounts.
    channel = Channel::Instagram.find_by(instagram_id: @entry[:id].to_s)
    return unless channel

    inbox = channel.account.inboxes.find_by(name: DESTINATION, channel_type: 'Channel::Api')
    unless inbox
      Rails.logger.warn('Instagram comments inbox unavailable; no message imported')
      return
    end

    # Serialize by inbox to avoid duplicate contact/conversation/message creation
    # when Meta retries the same webhook concurrently.
    created_message = nil
    inbox.with_lock do
      next if Message.exists?(inbox_id: inbox.id, source_id: comment_id)

      contact_inbox = ContactInbox.find_by(inbox_id: inbox.id, source_id: author_id)
      unless contact_inbox
        contact = channel.account.contacts.create!(
          name: author_name.presence || "Instagram #{author_id.last(5)}"
        )
        contact_inbox = ContactInbox.create!(
          inbox: inbox, contact: contact, source_id: author_id
        )
      end

      contact = contact_inbox.contact
      thread = inbox.conversations
                    .where(contact_inbox_id: contact_inbox.id)
                    .where("additional_attributes ->> 'meta_comment_thread_id' = ?", media_id)
                    .order(created_at: :desc).first
      thread ||= Conversation.create!(
        account: channel.account,
        inbox: inbox,
        contact: contact,
        contact_inbox: contact_inbox,
        status: :open,
        additional_attributes: {
          'meta_comment_provider' => 'instagram',
          'meta_comment_thread_id' => media_id
        },
        custom_attributes: {
          'pipeline_comercial' => 'RR. SS.',
          'etapa_comercial' => 'Instagram Comentarios'
        }
      )

      # Keep user-managed pipeline/etapa on existing threads intact.
      message = Message.create!(
        account: channel.account,
        inbox: inbox,
        conversation: thread,
        sender: contact,
        message_type: :incoming,
        content: content,
        source_id: comment_id,
        content_attributes: {
          'meta_comment_provider' => 'instagram',
          'meta_comment_id' => comment_id,
          'meta_thread_id' => media_id,
          'meta_parent_id' => value[:parent_id].to_s.presence
        }.compact
      )
      created_message = message
      Rails.logger.info("Instagram comment ingested inbox=#{inbox.id} conversation=#{thread.id} message=#{message.id}")
    end

    # Fetch media outside the inbox row lock so Meta latency never delays DMs
    # or unrelated comment ingestion; attachment is best-effort.
    if created_message
      media_info = fetch_media_info(channel, media_id)
      if media_info.present?
        permalink = media_info['permalink'].to_s
        attrs = created_message.content_attributes
        attrs = attrs.merge('media_permalink' => permalink) if permalink.start_with?('https://www.instagram.com/')
        caption = media_info['caption'].to_s
        attrs = attrs.merge('publication_caption' => caption) if caption.present?
        created_message.update!(content_attributes: attrs) if attrs != created_message.content_attributes
        if media_info['media_type'] == 'VIDEO'
          SocialComments::PublicationMediaService.new(
            message: created_message, provider: 'instagram', publication_id: media_id
          ).instagram!(channel: channel)
        else
          attach_publication_thumbnail(created_message, media_info, media_id)
        end
      end
    end
  end
  private

  def fetch_media_info(channel, media_id)
    uri = URI("https://graph.instagram.com/v25.0/#{media_id}")
    uri.query = URI.encode_www_form(
      fields: 'id,media_type,media_url,thumbnail_url,permalink,caption',
      access_token: channel.access_token
    )
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 8) do |http|
      http.get(uri.request_uri)
    end
    response.is_a?(Net::HTTPSuccess) ? JSON.parse(response.body) : {}
  rescue StandardError => e
    Rails.logger.warn("Instagram publication details unavailable: #{e.class}")
    {}
  end

  def attach_publication_thumbnail(message, media, media_id)
    thumbnail = media['thumbnail_url'].presence || media['media_url'].presence
    return unless thumbnail

    url = URI.parse(thumbnail)
    return unless url.scheme == 'https' && [
      'fbcdn.net', 'cdninstagram.com', 'instagram.com'
    ].any? { |domain| url.host == domain || url.host.end_with?(".#{domain}") }

    # Limit downloads to a small still image. Do not download the reel video itself.
    return if media['media_type'] == 'VIDEO' && media['thumbnail_url'].blank?

    file = URI.open(url.to_s, open_timeout: 6, read_timeout: 10)
    data = file.read(3_000_001)
    return if data.bytesize > 3_000_000

    content_type = file.content_type.to_s.downcase.split(';').first
    return unless %w[image/jpeg image/png image/webp].include?(content_type)

    extension = { 'image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp' }.fetch(content_type)
    message.attachments.create!(
      account: message.account,
      file_type: :image,
      meta: { 'instagram_publication' => true, 'media_id' => media_id },
      file: {
        io: StringIO.new(data),
        filename: "instagram-publicacion-#{media_id}.#{extension}",
        content_type: content_type
      }
    )
  rescue StandardError => e
    Rails.logger.warn("Instagram publication thumbnail unavailable: #{e.class}")
  ensure
    file&.close
  end
end
