class AddHitDiceToMonsters < ActiveRecord::Migration[8.0]
  # The seeded monsters already in the database get the hit dice their YAML now lists (db:seed never updates a monster).
  def up
    add_column :monsters, :hit_dice, :string

    Dir[Rails.root.join("db/seeds/monsters/*.yml")].each do |path|
      data = YAML.safe_load_file(path)
      execute "UPDATE monsters SET hit_dice = #{quote(data["hit_dice"])} WHERE name = #{quote(data["name"])}"
    end
  end

  def down
    remove_column :monsters, :hit_dice
  end
end
