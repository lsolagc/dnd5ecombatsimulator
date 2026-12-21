class AddWeaponToGambits < ActiveRecord::Migration[8.1]
  def change
    add_reference :gambits, :weapon, foreign_key: { on_delete: :nullify }
    add_check_constraint :gambits, "weapon_id IS NULL OR action_kind = 0", name: "gambits_weapon_only_on_attack"
  end
end
