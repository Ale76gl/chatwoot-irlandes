class CreateIrlandesMacroGroups < ActiveRecord::Migration[7.2]
  def change
    create_table :irlandes_macro_groups do |t|
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false, limit: 60
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :irlandes_macro_groups, 'account_id, lower(name)', unique: true,
              name: 'idx_irlandes_macro_groups_unique_name'
    add_reference :macros, :irlandes_macro_group, foreign_key: { to_table: :irlandes_macro_groups }, index: true
  end
end
