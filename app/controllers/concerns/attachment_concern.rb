module AttachmentConcern
  extend ActiveSupport::Concern

  def validate_and_prepare_attachments(actions, record = nil)
    blobs = []
    return [blobs, actions, nil] if actions.blank?

    sanitized = actions.map do |action|
      next action unless action[:action_name] == 'send_attachment'

      result = process_attachment_action(action, record, blobs)
      return [nil, nil, I18n.t('errors.attachments.invalid')] unless result

      result
    end

    [blobs, sanitized, nil]
  end

  private

  def process_attachment_action(action, record, blobs)
    params = action[:action_params]
    return nil unless params.is_a?(Array) && params.any?

    normalized_ids = []
    caption = nil
    params.each_with_index do |value, index|
      blob = ActiveStorage::Blob.find_signed(value.to_s) if value.is_a?(String)
      if blob
        normalized_ids << blob.id
        blobs << blob unless blob_already_attached?(record, blob.id)
      elsif blob_already_attached?(record, value)
        normalized_ids << value.to_i
      elsif index == params.length - 1 && value.is_a?(String) && normalized_ids.any? && value.length <= 1024 &&
            !value.match?(/\A\d+\z/) && !value.match?(/\AeyJ[A-Za-z0-9_-]+--[a-f0-9]+\z/)
        caption = value
      else
        return nil
      end
    end

    return nil if normalized_ids.empty?

    action.merge(action_params: normalized_ids.uniq + [caption].compact)
  end

  def blob_already_attached?(record, blob_id)
    record&.files&.any? { |f| f.blob_id == blob_id.to_i }
  end
end
