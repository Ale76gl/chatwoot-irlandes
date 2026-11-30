require 'uri'

# Typed, fail-closed input for an Irlandes WhatsApp interactive macro.
# No API credentials, business rules or outgoing side-effects live here.
class Macros::IrlandesInteractivePayload
  MAX_BODY = 1024
  MAX_BUTTON_TITLE = 20
  MAX_BUTTON_ID = 256
  MAX_URL_BUTTON = 20

  attr_reader :body, :mode, :buttons, :cta, :media_blob_id

  def initialize(value)
    data = value.is_a?(String) && value.bytesize <= 4096 ? JSON.parse(value) : nil
    raise ArgumentError, 'Invalid macro interactive JSON' unless data.is_a?(Hash)

    @body = data.fetch('text', nil)
    @mode = data.fetch('mode', nil)
    @media_blob_id = data['media_blob_id']
    raise ArgumentError, 'Invalid macro interactive body' unless @body.is_a?(String) && @body.present? && @body.length <= MAX_BODY
    raise ArgumentError, 'Invalid macro interactive mode' unless %w[reply url].include?(@mode)
    raise ArgumentError, 'Invalid macro media blob' if @media_blob_id.present? && !@media_blob_id.to_s.match?(/\A[1-9][0-9]{0,15}\z/)

    if mode == 'reply'
      @buttons = data['buttons']
      raise ArgumentError, 'Invalid macro buttons count' unless @buttons.is_a?(Array) && @buttons.length.between?(1, 3)
      raise ArgumentError, 'Invalid macro buttons' unless @buttons.all? do |button|
        button.is_a?(Hash) && button.keys.sort == %w[title value] &&
          button['title'].is_a?(String) && button['title'].length.between?(1, MAX_BUTTON_TITLE) &&
          button['value'].is_a?(String) && button['value'].length.between?(1, MAX_BUTTON_ID)
      end
      raise ArgumentError, 'Duplicate macro button IDs' unless @buttons.pluck('value').uniq.size == @buttons.size
      raise ArgumentError, 'Unexpected URL button' if data['url'].present? || data['url_label'].present?
    else
      raise ArgumentError, 'Mixed URL/media interactive messages require an approved template' if @media_blob_id.present?
      raise ArgumentError, 'Unexpected reply buttons' if data['buttons'].present?
      label = data['url_label']
      url = data['url']
      raise ArgumentError, 'Invalid URL button text' unless label.is_a?(String) && label.length.between?(1, MAX_URL_BUTTON)
      raise ArgumentError, 'Invalid URL button' unless url.is_a?(String) && url.bytesize <= 2048
      uri = URI.parse(url)
      raise ArgumentError, 'HTTPS URL required' unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil? && uri.fragment.nil?
      @cta = { 'display_text' => label, 'url' => uri.to_s }
    end
  rescue JSON::ParserError, URI::InvalidURIError
    raise ArgumentError, 'Invalid macro interactive payload'
  end
end
