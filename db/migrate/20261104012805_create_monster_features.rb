class CreateMonsterFeatures < ActiveRecord::Migration[8.0]
  def change
    create_table :monster_features do |t|
      t.references :monster, null: false, foreign_key: true, index: false
      t.string :name, null: false
      t.string :slug, null: false
      t.jsonb :effect_payload, null: false

      t.timestamps
    end
    add_index :monster_features, [ :monster_id, :slug ], unique: true
  end
end
