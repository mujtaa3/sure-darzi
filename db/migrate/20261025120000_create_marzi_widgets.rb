class CreateMarziWidgets < ActiveRecord::Migration[8.1]
  def change
    create_table :marzi_widgets, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.references :user, null: false, foreign_key: true, type: :uuid, index: false
      t.string :status, null: false, default: "generating"
      t.text :prompt, null: false
      t.string :title
      t.text :html
      t.string :requested_capabilities, array: true, null: false, default: []
      t.string :granted_capabilities, array: true, null: false, default: []
      t.string :libs, array: true, null: false, default: []
      t.text :error
      t.string :served_model
      t.boolean :fallback_used, null: false, default: false
      t.jsonb :usage, null: false, default: {}
      t.text :state
      t.jsonb :previous
      t.jsonb :refinements, null: false, default: []
      t.timestamps
    end

    add_index :marzi_widgets, [ :user_id, :created_at ]
    add_check_constraint :marzi_widgets,
      "status IN ('generating', 'awaiting_approval', 'ready', 'failed')",
      name: "chk_marzi_widgets_status"
    add_check_constraint :marzi_widgets,
      "state IS NULL OR octet_length(state) <= 64000",
      name: "chk_marzi_widgets_state_size"
  end
end
