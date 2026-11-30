# Fôlego planner, stage 2-3 (fork-only): the family's chosen method and plan
# versions, the adjustments proposed to close the monthly gap (applied to the
# real series/envelopes with the previous state kept for undo), and the weekly
# activities of the journey.
class CreateFolegoPlanTables < ActiveRecord::Migration[8.1]
  def change
    create_table :folego_plans, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid, index: { unique: true }
      t.string :method_key
      t.integer :version, null: false, default: 0
      t.string :adjustments_status, null: false, default: "idle"
      t.text :adjustments_error
      t.timestamps
    end

    create_table :folego_plan_versions, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.integer :number, null: false
      t.string :reason, null: false
      t.string :method_key
      t.jsonb :snapshot, null: false, default: {}
      t.timestamps
    end
    add_index :folego_plan_versions, [ :family_id, :number ], unique: true

    create_table :folego_adjustments, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.string :kind, null: false
      t.string :source, null: false, default: "rules"
      t.string :status, null: false, default: "proposed"
      t.string :title, null: false
      t.text :rationale
      t.decimal :monthly_impact, precision: 19, scale: 4, null: false, default: 0
      t.string :target_type
      t.uuid :target_id
      t.jsonb :params, null: false, default: {}
      t.datetime :applied_at
      t.timestamps
    end
    add_index :folego_adjustments, [ :family_id, :status ]
    add_index :folego_adjustments, [ :target_type, :target_id ]

    create_table :folego_activities, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.date :week_start, null: false
      t.string :key, null: false
      t.string :title, null: false
      t.text :body
      t.string :href
      t.datetime :done_at
      t.timestamps
    end
    add_index :folego_activities, [ :family_id, :week_start, :key ], unique: true
  end
end
