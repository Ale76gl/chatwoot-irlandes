class CreateWhatsappPendingStatusEvents < ActiveRecord::Migration[8.0]
  def change
    create_table :whatsapp_pending_status_events do |t|
      t.references :inbox, null: false, index: true
      t.string :message_source_id, null: false
      t.string :payload_digest, null: false
      t.jsonb :status_payload, null: false, default: {}
      t.timestamps
    end

    add_index :whatsapp_pending_status_events, [:inbox_id, :message_source_id], name: 'idx_wa_pending_status_by_inbox_wamid'
    add_index :whatsapp_pending_status_events, :payload_digest, unique: true, name: 'idx_wa_pending_status_unique_payload'
  end
end
