require "test_helper"

class CombatantTest < ActiveSupport::TestCase
  test "its weapons come in the order they were added, and go with it" do
    combatant = combatants(:aragorn_combatant)
    bow = combatant.weapons.create!(name: "Arco curto", attack_type: :ranged_weapon, range: 80, damage_dice: "1d6")

    assert_equal [ weapons(:aragorn_weapon), bow ], combatant.weapons.to_a
    assert_difference -> { Weapon.count }, -2 do
      combatant.destroy!
    end
  end

  test "defenses reads and writes the three columns" do
    combatant = combatants(:aragorn_combatant)
    combatant.defenses = { "fire" => "R", "cold" => "I" }

    assert_equal({ "cold" => "I", "fire" => "R" }, combatant.defenses.to_h)
    assert combatant.resistances.dig("damage_types", "fire")
    assert_not combatant.immunities.dig("damage_types", "fire")
  end

  test "a damage type has one defense at most" do
    combatant = combatants(:aragorn_combatant)
    combatant.immunities["damage_types"]["fire"] = true
    combatant.resistances["damage_types"]["fire"] = true

    assert_not combatant.valid?
    assert_includes combatant.errors[:base], "Um tipo de dano tem uma defesa só (fire: imunidade e resistência)"

    combatant.vulnerabilities["damage_types"]["fire"] = true
    assert_not combatant.valid?
    assert_includes combatant.errors[:base], "Um tipo de dano tem uma defesa só (fire: imunidade, resistência e vulnerabilidade)"
  end
end
