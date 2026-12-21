class RemoveWeaponFromCombatants < ActiveRecord::Migration[8.1]
  def change
    remove_column :combatants, :attack_bonus, :integer, default: 0, null: false
    remove_column :combatants, :damage_dice, :string, default: "1d4", null: false
    remove_column :combatants, :damage_type, :string, default: "bludgeoning", null: false
  end
end
