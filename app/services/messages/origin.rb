module Messages::Origin
  # Meta coexistence echoes are inserted directly by the WhatsApp ingress with no agent sender.
  EXPRESSION = <<~SQL.squish.freeze
    CASE
      WHEN messages.message_type = 1 AND messages.sender_type IS NULL
        AND messages.source_id LIKE 'wamid.%'
        AND (messages.content_attributes #>> '{}')::jsonb -> 'external_echo' = 'true'::jsonb
        AND EXISTS (SELECT 1 FROM inboxes WHERE inboxes.id = messages.inbox_id AND inboxes.channel_type = 'Channel::Whatsapp')
        THEN 'whatsapp_external'
      WHEN (messages.content_attributes #>> '{}')::jsonb ->> 'irlandes_message_origin' IN ('chatwoot', 'n8n', 'typebot', 'api', 'automation')
        THEN (messages.content_attributes #>> '{}')::jsonb ->> 'irlandes_message_origin'
      WHEN (messages.content_attributes #>> '{}')::jsonb ->> 'automation_source' IS NOT NULL THEN 'automation'
      WHEN messages.message_type IN (1, 3) AND messages.sender_type = 'User' THEN 'chatwoot'
      ELSE 'unknown'
    END
  SQL

  def self.from_request(api:, attributes:)
    return 'chatwoot' unless api

    case attributes['automation_source']
    when 'irlandes_n8n_modular_prod', 'irlandes_typebot' then 'typebot'
    when 'irlandes_n8n' then 'n8n'
    else 'api'
    end
  end
end
