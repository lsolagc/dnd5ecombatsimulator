require "test_helper"

class MonsterFeatureTest < ActiveSupport::TestCase
  setup do
    @monster = Monster.create!(name: "Kobold", challenge_rating: 0.125, size: "small", creature_type: "humanoid")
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
    assert_equal [ "can't be blank" ], errors_for(nil)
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

  test "a name and a slug unique within its monster" do
    payload = { kind: "damage", roll: "1d4", target: "enemy" }
    @monster.monster_features.create!(name: "Adaga", slug: "dagger", effect_payload: payload)

    assert_includes MonsterFeature.new(monster: @monster, name: "Adaga", slug: "dagger", effect_payload: payload).tap(&:valid?).errors[:slug], "has already been taken"
    other = Monster.create!(name: "Rat", challenge_rating: 0, size: "tiny", creature_type: "beast")
    assert MonsterFeature.new(monster: other, name: "Adaga", slug: "dagger", effect_payload: payload).valid?
    assert_includes MonsterFeature.new(monster: @monster, slug: "x", effect_payload: payload).tap(&:valid?).errors[:name], "can't be blank"
  end
end
