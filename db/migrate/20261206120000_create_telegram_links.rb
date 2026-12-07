class CreateTelegramLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :telegram_links, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.bigint :chat_id
      t.string :telegram_username
      t.string :link_token_digest
      t.datetime :link_token_expires_at
      t.datetime :linked_at
      t.references :default_account, type: :uuid, foreign_key: { to_table: :accounts, on_delete: :nullify }
      t.references :assistant_chat, type: :uuid, foreign_key: { to_table: :chats, on_delete: :nullify }
      t.string :reminder_time
      t.date :last_reminded_on
      t.timestamps
    end

    add_index :telegram_links, :chat_id, unique: true
    add_index :telegram_links, :link_token_digest, unique: true
  end
end
