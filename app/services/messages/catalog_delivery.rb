class Messages::CatalogDelivery
  include DataHelper

  ACCOUNT_ID = 1
  INBOX_IDS = [20, 21].freeze
  TEMPLATE = 'catalogo_mayorista_link_boton'.freeze
  CYCLE_ATTRIBUTE = 'irlandes_catalog_cycle'.freeze
  CONTENT_ATTRIBUTES = "(messages.content_attributes #>> '{}')::jsonb".freeze
  ADDITIONAL_ATTRIBUTES = "(messages.additional_attributes #>> '{}')::jsonb".freeze
  class StaleCycle < StandardError; end

  attr_reader :deduplicated

  def initialize(conversation, params, api:)
    @conversation = conversation
    @params = params
    @api = api
    @deduplicated = false
  end

  def perform
    catalog = catalog?
    incoming_cycle = @params[:irlandes_catalog_cycle]
    guarded = @api && in_scope? && incoming_cycle.present?
    return yield unless catalog || guarded

    @resend = @params[:template_params].delete(:irlandes_catalog_resend) if @params[:template_params].respond_to?(:delete)
    @conversation.with_lock do
      @cycle = @conversation.custom_attributes.fetch(CYCLE_ATTRIBUTE, 0).to_i
      raise StaleCycle if guarded && incoming_cycle.to_s != @cycle.to_s

      next yield unless catalog

      attributes = @params[:content_attributes]
      attributes = attributes.is_a?(String) ? safe_parse_json(attributes) : convert_to_hash(attributes)
      attributes = attributes.to_h.stringify_keys
      occurrence = @api && attributes['irlandes_followup_key'].presence
      marker = @api && attributes['irlandes_delivery_id'].presence
      raise StaleCycle if marker && !guarded && @cycle.positive?
      deliveries = catalog_messages
      existing = deliveries.find_by("#{CONTENT_ATTRIBUTES} ->> 'irlandes_delivery_id' = ?", marker) if marker
      if occurrence
        existing ||= deliveries.find_by("#{CONTENT_ATTRIBUTES} ->> 'irlandes_followup_key' = ?", occurrence)
      elsif @api || @resend != true
        existing ||= deliveries.order(:id).first
      else
        # A deliberate resend cannot race an in-flight submission or retry the same UI request.
        existing ||= deliveries.where(source_id: [nil, '']).where.not(status: :failed).order(:id).first
        if @params[:echo_id].present?
          existing ||= deliveries.find_by("#{CONTENT_ATTRIBUTES} ->> 'irlandes_catalog_nonce' = ?", @params[:echo_id].to_s)
        end
      end
      if existing
        @deduplicated = true
        next existing
      end

      @params[:content_attributes] = attributes.merge(
        'whatsapp_template' => TEMPLATE, CYCLE_ATTRIBUTE => @cycle, 'irlandes_catalog_stage' => @conversation.custom_attributes['etapa_comercial'],
        'irlandes_catalog_contact_id' => @conversation.contact_id, 'irlandes_catalog_nonce' => (@params[:echo_id] unless @api)
      )
      yield
    end
  end

  private

  def in_scope?
    @conversation.account_id == ACCOUNT_ID && INBOX_IDS.include?(@conversation.inbox_id) &&
      @conversation.inbox.channel_type == 'Channel::Whatsapp'
  end

  def catalog?
    in_scope? && @params[:template_params]&.[](:name) == TEMPLATE &&
      !ActiveModel::Type::Boolean.new.cast(@params[:private]) && [nil, 'outgoing'].include?(@params[:message_type])
  end

  def catalog_messages
    @conversation.messages.where(private: false, message_type: [:outgoing, :template])
                 .where("COALESCE(#{CONTENT_ATTRIBUTES} ->> '#{CYCLE_ATTRIBUTE}', '0') = ?", @cycle.to_s)
                 .where("COALESCE(#{CONTENT_ATTRIBUTES} ->> 'whatsapp_template', #{ADDITIONAL_ATTRIBUTES} #>> '{template_params,name}') = ?", TEMPLATE)
  end
end
