require "test_helper"

class MonsterFeatureTest < ActiveSupport::TestCase
  setup do
    @monster = create_monster
  end

  def errors_for(payload)
    MonsterFeature.new(monster: @monster, name: "Adaga", slug: "dagger", effect_payload: payload).tap(&:valid?).errors[:effect_payload]
  end

  test "its effect payload fits the effect vocabulary" do
    ray = { kind: "damage", attack: "ranged_spell", range: 60, attack_bonus: 4, roll: "1d8", damage_type: "cold", target: "enemy" }

    assert_empty errors_for(ray)
    assert_empty errors_for({ kind: "grants_activity", activity: %w[ disengage hide ], count: 1, as: "bonus_action" })
    assert_equal [ "has an unknown kind: \"teleport\"" ], errors_for({ kind: "teleport" })
    assert_equal [ "attack_bonus must be of type integer" ], errors_for(ray.merge(attack_bonus: "+4"))
    assert_equal [ "activity must be one of weapon_attack, disengage, hide, or a list of them" ],
      errors_for({ kind: "grants_activity", activity: %w[ disengage fly ], count: 1, as: "bonus_action" })
    [ nil, "", [], {}, false ].each { assert_equal [ "can't be blank" ], errors_for(it), it.inspect }
    [ "text", 5, true, [ "a" ] ].each { assert_equal [ "must be an object" ], errors_for(it), it.inspect }
  end

  test "a spell attack declares its attack_bonus and its range; a weapon is no payload, it is one of the monster's weapons" do
    %w[ melee_spell ranged_spell ].each do |attack|
      payload = { kind: "damage", attack:, range: 5, roll: "1d4 + 2", target: "enemy" }

      assert_equal [ "is missing attack_bonus" ], errors_for(payload)
      assert_equal [ "is missing attack_bonus" ], errors_for(payload.deep_stringify_keys)
      assert_equal [ "is missing range" ], errors_for(payload.except(:range).merge(attack_bonus: 0))
      assert_equal [ "range must be an integer of at least 1" ], errors_for(payload.merge(attack_bonus: 0, range: 0))
      assert_empty errors_for(payload.merge(attack_bonus: 0))
    end
    assert_equal [ "attack must be one of melee_spell, ranged_spell" ],
                 errors_for({ kind: "damage", attack: "melee_weapon", range: 5, attack_bonus: 4, roll: "1d6 + 2", target: "enemy" })
    assert_empty errors_for({ kind: "damage", roll: "1d4", target: "enemy" })
  end

  test "a multiattack lists one or more of its own monster's weapons" do
    weapon = { attack_bonus: 4, damage_dice: "1d4 + 2" }
    create_monster(name: "Rat").combatant.weapons.create!(name: "Cauda", slug: "tail", **weapon)
    @monster.combatant.weapons.create!(name: "Mordida", slug: "bite", **weapon)
    @monster.combatant.weapons.create!(name: "Garra", slug: "claw", **weapon)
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
    other = create_monster(name: "Rat")
    assert MonsterFeature.new(monster: other, name: "Adaga", slug: "dagger", effect_payload: payload).valid?
    assert_includes MonsterFeature.new(monster: @monster, slug: "x", effect_payload: payload).tap(&:valid?).errors[:name], "can't be blank"
  end
end
