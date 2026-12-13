require "test_helper"

class MonsterFeatureTest < ActiveSupport::TestCase
  setup do
    @monster = Monster.create!(name: "Kobold", challenge_rating: 0.125, size: "small", creature_type: "humanoid", hit_dice: "2d6")
  end

  def errors_for(payload)
    MonsterFeature.new(monster: @monster, name: "Adaga", slug: "dagger", effect_payload: payload).tap(&:valid?).errors[:effect_payload]
  end

  test "its effect payload fits the effect vocabulary" do
    dagger = { kind: "damage", attack: "weapon", attack_bonus: 4, roll: "1d4 + 2", damage_type: "piercing", target: "enemy" }

    assert_empty errors_for(dagger)
    assert_empty errors_for({ kind: "grants_activity", activity: %w[ disengage hide ], count: 1, as: "bonus_action" })
    assert_equal [ "has an unknown kind: \"teleport\"" ], errors_for({ kind: "teleport" })
    assert_equal [ "attack_bonus must be of type integer" ], errors_for(dagger.merge(attack_bonus: "+4"))
    assert_equal [ "activity must be one of weapon_attack, disengage, hide, or a list of them" ],
      errors_for({ kind: "grants_activity", activity: %w[ disengage fly ], count: 1, as: "bonus_action" })
    [ nil, "", [], {}, false ].each { assert_equal [ "can't be blank" ], errors_for(it), it.inspect }
    [ "text", 5, true, [ "a" ] ].each { assert_equal [ "must be an object" ], errors_for(it), it.inspect }
  end

  test "an attack, with a weapon or a spell, declares its attack_bonus" do
    %w[ weapon spell ].each do |attack|
      payload = { kind: "damage", attack:, roll: "1d4 + 2", target: "enemy" }

      assert_equal [ "is missing attack_bonus" ], errors_for(payload)
      assert_equal [ "is missing attack_bonus" ], errors_for(payload.deep_stringify_keys)
      assert_empty errors_for(payload.merge(attack_bonus: 0))
    end
    assert_empty errors_for({ kind: "damage", roll: "1d4", target: "enemy" })
  end

  test "a weapon targets an enemy, rolls a die and an optional number, and its save has a number for DC" do
    weapon = { kind: "damage", attack: "weapon", attack_bonus: 4, roll: "1d6 + 2", target: "enemy" }

    [ "1d6", "2d10 + 4", "1d6 - 1", "1d6+2" ].each { assert_empty errors_for(weapon.merge(roll: it)), it }
    [ "", "5", "d6", "0d6", "1d0", "1d6 +", "1d6 * 2", "1d6 + 1d4", "1d6 + 2 + 2", "1d6 + strength_modifier", "oops", "1d6\n" ].each do |roll|
      assert_equal [ "roll must be a die and an optional number on a weapon, like 1d6 + 2" ], errors_for(weapon.merge(roll:)), roll
    end
    %w[ self ally ].each { assert_equal [ "target must be enemy on a weapon" ], errors_for(weapon.merge(target: it)) }
    save = { ability: "constitution", dc: 11, on_success: "half" }
    assert_empty errors_for(weapon.merge(save:))
    assert_equal [ "save.dc must be a number on a weapon" ], errors_for(weapon.merge(save: save.merge(dc: "spell")))

    # Only a weapon.
    assert_empty errors_for({ kind: "damage", attack: "spell", attack_bonus: 4, roll: "1d6 + wisdom_modifier", target: "ally", save: save.merge(dc: "spell") })
    assert_empty errors_for({ kind: "heal", roll: "1d4 + 1d6", target: "self" })
  end

  test "a multiattack lists one or more of its own monster's weapons" do
    weapon = { kind: "damage", attack: "weapon", attack_bonus: 4, roll: "1d4 + 2", target: "enemy" }
    other = Monster.create!(name: "Rat", challenge_rating: 0, size: "tiny", creature_type: "beast", hit_dice: "1d4")
    other.monster_features.create!(name: "Cauda", slug: "tail", effect_payload: weapon)
    @monster.monster_features.create!(name: "Mordida", slug: "bite", effect_payload: weapon)
    @monster.monster_features.create!(name: "Garra", slug: "claw", effect_payload: weapon)
    @monster.monster_features.create!(name: "Sopro", slug: "breath", effect_payload: { kind: "damage", roll: "1d6", target: "enemy" })
    multiattack = ->(attacks) { errors_for({ kind: "multiattack", attacks: }) }

    [ %w[ bite claw ], %w[ claw claw bite ], %w[ bite ] ].each { assert_empty multiattack.(it) }
    [ [], %w[ bite horn ], %w[ breath ], %w[ bite tail ], [ nil ], [ 1 ], [ %w[ bite ] ] ].each do |attacks|
      assert_equal [ "attacks must list one or more of its monster's weapons: bite, claw" ], multiattack.(attacks), attacks.inspect
    end
    [ "bite", nil, { bite: 1 } ].each { assert_equal [ "attacks must be of type array" ], multiattack.(it) }
    assert_equal [ "is missing attacks" ], errors_for({ kind: "multiattack" })
    assert_not MonsterFeature.new(name: "x", slug: "x", effect_payload: { kind: "multiattack", attacks: %w[ bite ] }).valid?
  end

  test "an advantage names its roll and when it applies" do
    blood_frenzy = { kind: "advantage", roll: "weapon_attack", when: "target_wounded" }

    assert_empty errors_for(blood_frenzy)
    assert_equal [ "is missing when" ], errors_for(blood_frenzy.except(:when))
    assert_equal [ "roll must be one of weapon_attack" ], errors_for(blood_frenzy.merge(roll: "saving_throw"))
    assert_equal [ "when must be one of target_wounded" ], errors_for(blood_frenzy.merge(when: "always"))
  end

  test "a name and a slug unique within its monster" do
    payload = { kind: "damage", roll: "1d4", target: "enemy" }
    @monster.monster_features.create!(name: "Adaga", slug: "dagger", effect_payload: payload)

    assert_includes MonsterFeature.new(monster: @monster, name: "Adaga", slug: "dagger", effect_payload: payload).tap(&:valid?).errors[:slug], "has already been taken"
    other = Monster.create!(name: "Rat", challenge_rating: 0, size: "tiny", creature_type: "beast", hit_dice: "1d4")
    assert MonsterFeature.new(monster: other, name: "Adaga", slug: "dagger", effect_payload: payload).valid?
    assert_includes MonsterFeature.new(monster: @monster, slug: "x", effect_payload: payload).tap(&:valid?).errors[:name], "can't be blank"
  end
end
