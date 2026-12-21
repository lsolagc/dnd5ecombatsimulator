require "test_helper"

class WeaponTest < ActiveSupport::TestCase
  test "a new weapon is a 5-foot melee weapon, +0 to hit, bludgeoning, its slug from its name" do
    weapon = combatants(:merlin_combatant).weapons.create!(name: "Espada longa (duas mãos)", damage_dice: "1d10")

    assert weapon.melee_weapon?
    assert_equal [ 5, 0, "bludgeoning", "espada-longa-duas-maos" ], [ weapon.range, weapon.attack_bonus, weapon.damage_type, weapon.slug ]
  end

  test "takes the dice alone or a stat block's final damage, and refuses anything else" do
    weapon = weapons(:aragorn_weapon)

    [ "1d8", "1d6 + 2", "2d4-1" ].each { |dice| assert weapon.tap { it.damage_dice = dice }.valid?, dice }
    [ "oops", "d8", "1d8 + x", "" ].each { |dice| assert_not weapon.tap { it.damage_dice = dice }.valid?, dice }
  end

  test "refuses an unknown damage type, a range that is not a positive number, and a second slug on the same combatant" do
    weapon = weapons(:aragorn_weapon)

    assert_not weapon.tap { it.damage_type = "not-a-real-type" }.valid?
    assert_not weapons(:thorin_weapon).tap { it.range = 0 }.valid?
    assert_not Weapon.new(combatant: weapon.combatant, name: "Outra", slug: weapon.slug, damage_dice: "1d4").valid?
    assert Weapon.new(combatant: combatants(:merlin_combatant), name: "Outra", slug: "outra", damage_dice: "1d4").valid?
  end

  test "reads and writes its range in 5-foot squares" do
    weapon = weapons(:aragorn_weapon)
    weapon.range_in_squares = "16"

    assert_equal 80, weapon.range
    assert_equal 16, weapon.range_in_squares
  end
end
