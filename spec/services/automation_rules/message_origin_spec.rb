require 'rails_helper'

RSpec.describe AutomationRules::ConditionsFilterService do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false,
            phone_number: "+5411888#{account.id.to_s.rjust(6, '0')}")
  end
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

  %w[cliente v1 v2 v3 v4].each do |label|
    it "preserves the #{label} exclusion on the conversation and its contact" do
      echo = conversation.messages.create!(account: account, inbox: inbox, message_type: :outgoing, status: :delivered,
                                           source_id: 'wamid.synthetic', content: 'Texto sintético', content_attributes: { external_echo: true })
      rule = build(:automation_rule, account: account, event_name: 'message_created', conditions: [
                     { 'attribute_key' => 'message_origin', 'values' => ['whatsapp_external'],
                       'filter_operator' => 'equal_to', 'query_operator' => 'and' },
                     { 'attribute_key' => 'labels', 'values' => [label], 'filter_operator' => 'not_equal_to' }
                   ])
      expect(described_class.new(rule, conversation, message: echo).perform).to be(true)
      conversation.contact.add_labels([label])
      expect(described_class.new(rule, conversation, message: echo).perform).to be(false)
      conversation.contact.update_labels([])
      conversation.add_labels([label])
      expect(described_class.new(rule, conversation, message: echo).perform).to be(false)
    end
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
