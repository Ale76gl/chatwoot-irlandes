require 'rails_helper'

RSpec.describe AutomationRules::ConditionsFilterService do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:agent) { create(:user, account: account) }

  def matches_origin?(message, origin)
    rule = build(:automation_rule, account: account, event_name: 'message_created', conditions: [
                   { 'attribute_key' => 'message_origin', 'values' => [origin], 'filter_operator' => 'equal_to' }
                 ])
    described_class.new(rule, conversation, message: message).perform
  end

  it 'matches a persisted WhatsApp coexistence echo' do
    echo = conversation.messages.create!(account: account, inbox: inbox, message_type: :outgoing, status: :delivered,
                                         source_id: 'wamid.synthetic', content: 'Texto sintético', content_attributes: { external_echo: true })
    expect(matches_origin?(echo, 'whatsapp_external')).to be(true)
  end

  {
    [false, 'irlandes_n8n'] => 'chatwoot',
    [true, 'irlandes_n8n'] => 'n8n',
    [true, 'irlandes_n8n_modular_prod'] => 'typebot',
    [true, nil] => 'api'
  }.each do |(api, source), origin|
    it "recognizes #{origin} and discards a client-supplied echo indicator" do
      params = ActionController::Parameters.new(
        content: 'Texto sintético', message_type: 'outgoing', source_id: 'wamid.synthetic',
        content_attributes: { external_echo: true, irlandes_message_origin: 'whatsapp_external', automation_source: source }.compact
      )
      sent = Messages::MessageBuilder.new(agent, conversation, params, api: api).perform
      expect(matches_origin?(sent, origin)).to be(true)
      expect(matches_origin?(sent, 'whatsapp_external')).to be(false)
    end
  end
end
