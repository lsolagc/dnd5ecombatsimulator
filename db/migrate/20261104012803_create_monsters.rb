class CreateMonsters < ActiveRecord::Migration[8.0]
  def change
    create_table :monsters do |t|
      t.string :name, null: false
      t.decimal :challenge_rating, precision: 6, scale: 3, null: false
      t.integer :size, null: false
      t.integer :creature_type, null: false

      t.timestamps
    end
    add_index :monsters, :name, unique: true
  end
end
