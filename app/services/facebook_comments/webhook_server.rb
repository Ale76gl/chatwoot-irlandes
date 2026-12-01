# frozen_string_literal: true

# Retains Messenger's native HMAC verification and DM dispatch. Adds support
# for 'feed' change events, which the upstream facebook-messenger server ignores.
class FacebookComments::WebhookServer < Integrations::Facebook::WebhookServer
  private

  def trigger(events)
    super

    return unless events['object'] == 'page'

    Array(events['entry']).each do |entry|
      Array(entry['changes']).each do |change|
        next unless change['field'] == 'feed'

        Webhooks::FacebookCommentsJob.perform_later(
          page_id: entry['id'].to_s,
          change: change
        )
      end
    end
  end
end
