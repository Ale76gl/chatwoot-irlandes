module AttachmentConcern
  extend ActiveSupport::Concern

  def validate_and_prepare_attachments(actions, record = nil)
    blobs = []
    return [blobs, actions, nil] if actions.blank?

    sanitized = actions.map do |action|
      if action[:action_name] == 'send_interactive_message'
        result = process_macro_interactive_attachment(action, record, blobs)
        return [nil, nil, I18n.t('errors.attachments.invalid')] unless result
        next result
      end
      next action unless action[:action_name] == 'send_attachment'

      result = process_attachment_action(action, record, blobs)
      return [nil, nil, I18n.t('errors.attachments.invalid')] unless result

      result
    end

    [blobs, sanitized, nil]
  end

  private

  def process_attachment_action(action, record, blobs)
    blob_id = action[:action_params].first
    blob = ActiveStorage::Blob.find_signed(blob_id.to_s)

    caption = action[:action_params].is_a?(Array) ? action[:action_params][1] : nil
    return nil unless caption.nil? || (caption.is_a?(String) && caption.length <= 1024)

    return action.merge(action_params: [blob.id, caption].compact).tap { blobs << blob } if blob.present?
    return action if blob_already_attached?(record, blob_id)

    nil
  end

  def process_macro_interactive_attachment(action, record, blobs)
    params = action[:action_params]
    return nil unless params.is_a?(Array) && params.size == 1 && params[0].is_a?(String)

    data = JSON.parse(params[0])
    return nil unless data.is_a?(Hash)
    signed = data['media_blob_id']
    return nil if signed.present? && data['mode'] == 'url'
    return action if signed.blank?

    blob = ActiveStorage::Blob.find_signed(signed.to_s)
    return nil if blob.nil? && (!record.is_a?(Macro) || !blob_already_attached?(record, signed))

    if blob
      return nil unless blob.content_type.start_with?('image/', 'video/')
      blobs << blob
      data['media_blob_id'] = blob.id.to_s
    end
    # The server owns the attachment ID; the browser cannot forge a different
    # macro's media reference during an update.
    action.merge(action_params: [JSON.generate(data)])
  rescue JSON::ParserError
    nil
  end

  def blob_already_attached?(record, blob_id)
    record&.files&.any? { |f| f.blob_id == blob_id.to_i }
  end
end
