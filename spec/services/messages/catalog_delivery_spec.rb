require 'rails_helper'

RSpec.describe Messages::CatalogDelivery do
  let(:account) { create(:account) }
  let(:channel) do
    create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false,
            phone_number: "+5411777#{account.id.to_s.rjust(6, '0')}")
  end
  let(:inbox) { channel.inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, custom_attributes: { 'etapa_comercial' => 'Catálogo' }).reload }
  let(:agent) { create(:user, account: account) }

  before do
    stub_const('Messages::CatalogDelivery::ACCOUNT_ID', account.id)
    stub_const('Messages::CatalogDelivery::INBOX_IDS', [inbox.id])
  end

  def deliver(marker: nil, api: true, resend: false, cycle: nil, occurrence: nil)
    params = ActionController::Parameters.new(
      message_type: 'outgoing', content: 'Catálogo de prueba', irlandes_catalog_cycle: cycle,
      template_params: { name: described_class::TEMPLATE, irlandes_catalog_resend: resend },
      content_attributes: { whatsapp_template: described_class::TEMPLATE,
                            irlandes_delivery_id: marker, irlandes_followup_key: occurrence }.compact
    )
    delivery = described_class.new(conversation, params, api: api)
    message = delivery.perform { Messages::MessageBuilder.new(agent, conversation, params, api: api).perform }
    [message, delivery.deduplicated]
  end

  it 'returns the same persisted catalog for distinct events while the provider is pending and after confirmation' do
    first, = deliver(marker: 'event-874')
    expect(deliver(marker: 'event-875').map { |value| value.respond_to?(:id) ? value.id : value }).to eq([first.id, true])
    first.update!(source_id: 'wamid.synthetic', status: :delivered)
    expect(deliver(marker: 'another').first.id).to eq(first.id)
    expect(conversation.messages.outgoing.count).to eq(1)
  end

  it 'shares the claim between a manual send and an automatic send and permits an explicit confirmed resend' do
    manual, = deliver(api: false)
    expect(deliver(marker: 'automatic').first.id).to eq(manual.id)
    expect(deliver(api: false, resend: true).first.id).to eq(manual.id)
    manual.update!(source_id: 'wamid.synthetic')
    expect(deliver(api: false, resend: true).first.id).not_to eq(manual.id)
  end

  it 'allows each configured follow-up occurrence once' do
    initial, = deliver(marker: 'initial')
    followup, = deliver(marker: 'followup-1', occurrence: 'scheduled-1')
    expect(followup.id).not_to eq(initial.id)
    expect(deliver(marker: 'followup-retry', occurrence: 'scheduled-1').first.id).to eq(followup.id)
    expect(conversation.messages.outgoing.count).to eq(2)
  end

  it 'rejects an outdated cycle and records a new catalog for the authorized replacement cycle' do
    initial, = deliver(marker: 'initial')
    conversation.update!(custom_attributes: { 'irlandes_catalog_cycle' => 19_653 })
    expect { deliver(marker: 'stale', cycle: 0) }.to raise_error(described_class::StaleCycle)
    new_message, = deliver(marker: 'new-cycle', cycle: 19_653)
    expect(new_message.id).not_to eq(initial.id)
    expect(new_message.content_attributes['irlandes_catalog_cycle']).to eq(19_653)
  end
end

RSpec.describe Messages::CatalogDelivery, 'concurrent requests' do
  self.use_transactional_tests = false

  it 'shares one claim across a manual send and three automatic jobs' do
    account = create(:account)
    channel = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false,
                     phone_number: "+5411999#{account.id.to_s.rjust(6, '0')}")
    inbox = channel.inbox
    stub_const('Messages::CatalogDelivery::ACCOUNT_ID', account.id)
    stub_const('Messages::CatalogDelivery::INBOX_IDS', [inbox.id])
    conversation_id = create(:conversation, account: account, inbox: inbox).id
    agent_id = create(:user, account: account).id
    barrier = Queue.new
    jobs = 4.times.map do |index|
      Thread.new do
        barrier.pop
        ActiveRecord::Base.connection_pool.with_connection do
          conversation = Conversation.find(conversation_id)
          agent = User.find(agent_id)
          params = ActionController::Parameters.new(
            content: 'Catálogo sintético', template_params: { name: described_class::TEMPLATE },
            content_attributes: { irlandes_delivery_id: "job-#{index}" }
          )
          api = index.positive?
          service = described_class.new(conversation, params, api: api)
          service.perform { Messages::MessageBuilder.new(agent, conversation, params, api: api).perform }.id
        end
      end
    end
    4.times { barrier << 1 }
    expect(jobs.map(&:value).uniq.size).to eq(1)
    expect(Conversation.find(conversation_id).messages.outgoing.count).to eq(1)
  ensure
    account&.destroy!
  end
end
