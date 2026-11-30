# Fôlego planner (fork-only): monthly envelopes, one-off planned entries,
# debt details for installment series, and AI-assisted spreadsheet imports.
# Kept in their own folego_* tables so upstream merges never touch them.
class CreateFolegoTables < ActiveRecord::Migration[8.1]
  def change
    create_table :folego_spending_envelopes, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.references :category, foreign_key: { on_delete: :nullify }, type: :uuid
      t.string :name, null: false
      t.decimal :monthly_amount, precision: 19, scale: 4, null: false
      t.date :starts_on, null: false
      t.date :ends_on
      t.timestamps
    end

    create_table :folego_planned_entries, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.references :category, foreign_key: { on_delete: :nullify }, type: :uuid
      t.string :name, null: false
      t.date :month, null: false
      t.decimal :amount, precision: 19, scale: 4, null: false
      t.string :kind, null: false, default: "expense"
      t.string :source, null: false, default: "manual"
      t.timestamps
    end
    add_index :folego_planned_entries, [ :family_id, :month ]

    create_table :folego_debt_details, id: :uuid do |t|
      t.references :recurring_transaction, null: false, foreign_key: { on_delete: :cascade }, type: :uuid, index: { unique: true }
      t.decimal :monthly_interest_rate, precision: 7, scale: 4
      t.decimal :outstanding_balance, precision: 19, scale: 4
      t.string :lender
      t.timestamps
    end

    create_table :folego_spreadsheet_imports, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.references :user, foreign_key: { on_delete: :nullify }, type: :uuid
      t.string :status, null: false, default: "uploaded"
      t.string :filename
      t.jsonb :grid, null: false, default: []
      t.jsonb :proposal, null: false, default: {}
      t.text :error
      t.timestamps
    end
  end
end
