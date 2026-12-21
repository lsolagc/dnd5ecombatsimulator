class CreateWeapons < ActiveRecord::Migration[8.1]
  def change
    create_table :weapons do |t|
      t.references :combatant, null: false, foreign_key: true
      t.string :name, null: false
      t.string :slug, null: false
      t.integer :attack_type, null: false, default: 0
      t.integer :range, null: false, default: 5
      t.integer :attack_bonus, null: false, default: 0
      t.string :damage_dice, null: false
      t.string :damage_type, null: false, default: "bludgeoning"

      t.timestamps
    end
    add_index :weapons, %i[combatant_id slug], unique: true
  end
end
