# frozen_string_literal: true

require 'net/http'
require 'tempfile'
require 'json'

# Best-effort media retrieval for comments. Downloads the actual video to
# ActiveStorage, so a disappearing CDN URL won't break older conversations.
# Never blocks comment creation if Meta doesn't provide a playable video.
class SocialComments::PublicationMediaService
  MAX_VIDEO_BYTES = 25 * 1024 * 1024
  MAX_IMAGE_BYTES = 5 * 1024 * 1024
  ALLOWED_CDNS = %w[fbcdn.net cdninstagram.com instagram.com].freeze

  def initialize(message:, provider:, publication_id:)
    @message = message
    @provider = provider
    @publication_id = publication_id
  end

  def instagram!(channel:)
    return if @message.attachments.where(file_type: Attachment.file_types.fetch('video')).exists?

    info = graph_get(
      "https://graph.instagram.com/v25.0/#{@publication_id}",
      fields: 'id,media_type,media_url,thumbnail_url,permalink,caption',
      token: channel.access_token
    )
    return if info.blank?

    store_permalink(info['permalink'])
    store_caption(info['caption'])
    if info['media_type'].to_s == 'VIDEO'
      attached = download_video(info['media_url'])
      remove_prior_stills if attached
    elsif info['media_type'].to_s == 'IMAGE'
      download_image(info['media_url']) if @message.attachments.where(file_type: Attachment.file_types.fetch('image')).none?
    elsif info['media_type'].to_s == 'CAROUSEL_ALBUM'
      # Album cover: retain the original post permalink for all slides.
      download_image(info['media_url']) if info['media_url'].present? && @message.attachments.none?
    end
  end

  def facebook!(channel:)
    return if @message.attachments.where(file_type: Attachment.file_types.fetch('video')).exists?

    # A permalink can be formed from the verified post ID even if a page token
    # cannot fetch post metadata yet (for example until OAuth is renewed).
    store_permalink("https://www.facebook.com/#{@publication_id}") if @message.content_attributes['media_permalink'].blank?
    info = graph_get(
      "https://graph.facebook.com/v24.0/#{@publication_id}",
      fields: 'id,message,permalink_url,attachments{type,media,target,url,subattachments}',
      token: channel.page_access_token
    )
    return if info.blank?

    store_permalink(info['permalink_url'])
    store_caption(info['message'])
    attachment = Array(info.dig('attachments', 'data')).first || {}
    target_id = attachment.dig('target', 'id')
    media_type = attachment['type'].to_s
    if media_type.match?(/video/i) && target_id.present?
      video = graph_get(
        "https://graph.facebook.com/v24.0/#{target_id}",
        fields: 'id,source,permalink_url',
        token: channel.page_access_token
      )
      if video.present?
        store_permalink(video['permalink_url']) if video['permalink_url'].present?
        attached = download_video(video['source'])
        remove_prior_stills if attached
      end
    elsif media_type.match?(/photo|image|album/i)
      image_url = attachment.dig('media', 'image', 'src')
      download_image(image_url) if image_url.present? && @message.attachments.none?
    end
  end

  private

  def graph_get(url, fields:, token:)
    uri = URI.parse(url)
    return {} unless uri.scheme == 'https' && %w[graph.instagram.com graph.facebook.com].include?(uri.host)

    uri.query = URI.encode_www_form(fields: fields, access_token: token)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 6, read_timeout: 10) do |http|
      http.get(uri.request_uri)
    end
    return {} unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  rescue StandardError => e
    Rails.logger.warn("Social comment media lookup unavailable provider=#{@provider} error=#{e.class}")
    {}
  end

  def store_permalink(link)
    uri = URI.parse(link.to_s)
    permitted = @provider == 'instagram' ? 'instagram.com' : 'facebook.com'
    return unless uri.scheme == 'https' && (uri.host == permitted || uri.host.end_with?(".#{permitted}"))

    current = @message.content_attributes || {}
    @message.update!(content_attributes: current.merge('media_permalink' => uri.to_s))
  rescue URI::InvalidURIError
    nil
  end

  def store_caption(caption)
    text = caption.to_s.strip
    return if text.blank?
    @message.update!(content_attributes: (@message.content_attributes || {}).merge('publication_caption' => text.first(10_000)))
  end

  def trusted_cdn?(uri)
    uri.scheme == 'https' && ALLOWED_CDNS.any? do |domain|
      uri.host == domain || uri.host.end_with?(".#{domain}")
    end
  end

  def download_video(raw_url)
    download_media(raw_url, kind: :video)
  end

  def download_image(raw_url)
    download_media(raw_url, kind: :image)
  end

  def download_media(raw_url, kind:)
    uri = URI.parse(raw_url.to_s)
    return false unless trusted_cdn?(uri)

    downloaded = false
    media_type = nil
    max_bytes = kind == :video ? MAX_VIDEO_BYTES : MAX_IMAGE_BYTES
    Tempfile.create(['social-comment-', kind == :video ? '.mp4' : '.jpg']) do |tmp|
      # Ruby Tempfile defaults to text encoding. Raw MP4/JPEG bytes must never
      # be transcoded to UTF-8 (Encoding::UndefinedConversionError).
      tmp.binmode
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 6, read_timeout: 25) do |http|
        request = Net::HTTP::Get.new(uri.request_uri)
        http.request(request) do |response|
          return false unless response.is_a?(Net::HTTPSuccess)
          media_type = response['content-type'].to_s.split(';').first.downcase
          allowed = kind == :video ? %w[video/mp4] : %w[image/jpeg image/png image/webp]
          return false unless allowed.include?(media_type)
          return false if response['content-length'].to_i > max_bytes

          count = 0
          response.read_body do |chunk|
            count += chunk.bytesize
            return false if count > max_bytes

            tmp.write(chunk)
          end
        end
      end
      return false if tmp.size.zero?

      tmp.rewind
      attachment_type = kind == :video ? :video : :image
      extension = kind == :video ? 'mp4' : { 'image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp' }.fetch(media_type)
      attachment = @message.attachments.create!(
        account: @message.account,
        file_type: attachment_type,
        meta: { 'social_publication' => true, 'provider' => @provider, 'publication_id' => @publication_id },
        file: {
          io: tmp,
          filename: "#{@provider}-publicacion-#{@publication_id.to_s.gsub(/[^a-zA-Z0-9_-]/, '_')}.#{extension}",
          content_type: media_type
        }
      )
      downloaded = attachment.file.attached?
    end
    downloaded
  rescue StandardError => e
    Rails.logger.warn("Social comment media unavailable provider=#{@provider} kind=#{kind} error=#{e.class} details=#{e.message.to_s.slice(0, 150)}")
    false
  end

  def remove_prior_stills
    @message.attachments.where(file_type: Attachment.file_types.fetch('image')).each do |attachment|
      next unless attachment.meta&.[]('instagram_publication') || attachment.meta&.[]('social_publication')

      attachment.destroy!
    end
  end
end
