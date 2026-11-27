unless ActiveRecord::Base.connection.select_value('SELECT current_database()') == 'origin_catalog_qa'
  abort 'Use the dedicated origin_catalog_qa database'
end

ActiveJob::Base.queue_adapter = :test
Event = Struct.new(:data)
def condition(key, value, operator = 'equal_to', chain = 'and')
  { 'attribute_key' => key, 'values' => [value], 'query_operator' => chain, 'filter_operator' => operator }
end

ActiveRecord::Base.transaction do
  account = Account.create!(name: 'Irlandés fixture')
  account.labels.create!(title: 'v1', color: '#258A70')
  account.custom_attribute_definitions.create!(attribute_display_name: 'Primer mensaje', attribute_key: 'primer_mensaje',
                                               attribute_display_type: :text, attribute_model: :contact_attribute)
  [[20, 1, 11, 21], [21, 3, 20, 22]].each do |inbox_id, assignee_id, first_rule_id, origin_rule_id|
    channel = Channel::Whatsapp.new(account: account, provider: 'whatsapp_cloud', phone_number: "+5411000000#{inbox_id}",
                                    provider_config: { source: 'embedded_signup' })
    channel.define_singleton_method(:sync_templates) {}
    channel.define_singleton_method(:validate_provider_config) {}
    channel.save!
    inbox = account.inboxes.create!(id: inbox_id, channel: channel, name: "Inbox fixture #{inbox_id}")
    user = User.new(id: assignee_id, name: "Fixture #{assignee_id}", email: "fixture#{assignee_id}@local.invalid",
                    password: 'FixtureOnly123!abc', password_confirmation: 'FixtureOnly123!abc')
    user.skip_confirmation!
    user.save!
    account.account_users.create!(user: user, role: :administrator)
    account.automation_rules.create!(
      id: first_rule_id, name: "First #{inbox_id}", active: true, event_name: 'message_created',
      conditions: [condition('inbox_id', inbox_id), condition('message_type', 'incoming'),
                   condition('labels', 'cliente', 'not_equal_to'), condition('labels', 'v1', 'not_equal_to', nil)],
      actions: [{ action_name: 'save_first_incoming_message', action_params: ['if_empty'] }]
    )
    account.automation_rules.create!(
      id: origin_rule_id, name: "Origin #{inbox_id}", active: true, event_name: 'message_created',
      conditions: [
        condition('inbox_id', inbox_id), condition('message_type', 'outgoing'), condition('message_origin', 'whatsapp_external'),
        *%w[cliente v1 v2 v3 v4].map { |label| condition('labels', label, 'not_equal_to') },
        condition('assignee_id', assignee_id, 'equal_to', nil)
      ],
      actions: [{ action_name: 'add_label', action_params: ['v1'] }]
    )
    contact = account.contacts.create!(name: "Fixture contact #{inbox_id}")
    contact_inbox = ContactInbox.create!(contact: contact, inbox: inbox, source_id: "5411999999#{inbox_id}")
    conversation = account.conversations.create!(contact: contact, inbox: inbox, contact_inbox: contact_inbox, assignee: user)
    notify = ->(m) { AutomationRuleListener.instance.message_created(Event.new({ message: m })) }
    arrive = ->(text) do
      m = conversation.messages.create!(account: account, inbox: inbox, sender: contact, message_type: :incoming, content: text)
      notify.call(m)
    end
    arrive.call('Primer texto sintético')
    raise "Rule #{first_rule_id} did not persist first text" unless contact.reload.custom_attributes['primer_mensaje'] == 'Primer texto sintético'
    arrive.call('Segundo texto sintético')
    raise "Rule #{first_rule_id} replaced first text" unless contact.reload.custom_attributes['primer_mensaje'] == 'Primer texto sintético'

    %w[cliente v1 v2 v3 v4].each do |label|
      contact.update_labels([label])
      local_echo = conversation.messages.create!(account: account, inbox: inbox, message_type: :outgoing, status: :delivered,
                                                source_id: "wamid.fixture.#{inbox_id}.#{label}", content: 'Eco de prueba',
                                                content_attributes: { external_echo: true })
      notify.call(local_echo)
      raise "Rule #{origin_rule_id} bypassed #{label}" if conversation.reload.label_list.include?('v1')
    end
    contact.update_labels([])
    echo = conversation.messages.create!(account: account, inbox: inbox, message_type: :outgoing, status: :delivered,
                                         source_id: "wamid.fixture.#{inbox_id}", content: 'Eco de prueba', content_attributes: { external_echo: true })
    notify.call(echo)
    raise "Rule #{origin_rule_id} did not add V1" unless conversation.reload.label_list.include?('v1')
    puts "Rules ##{first_rule_id} and ##{origin_rule_id} pass in inbox ##{inbox_id}"
  end
  raise ActiveRecord::Rollback
end
