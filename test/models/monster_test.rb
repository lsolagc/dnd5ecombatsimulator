require "test_helper"

class MonsterTest < ActiveSupport::TestCase
  def build(**attrs)
    Monster.new(name: "Kobold", challenge_rating: 0.125, size: "small", creature_type: "humanoid", hit_dice: "2d6", **attrs)
  end

  test "creates its Combatant, a monster one, outside the player characters" do
    monster = build(combatant_attributes: { armor_class: 12, dexterity: 15 })
    monster.save!

    assert monster.combatant.monster?
    assert_equal 12, monster.armor_class
    assert_equal 2, monster.dexterity_modifier
    assert_equal 2, monster.initiative
    assert_not_includes Combatant.player_characters, monster.combatant

    assert build(name: "Rat").tap(&:save!).combatant, "a combatant is created without combatant_attributes"
  end

  test "a challenge rating from the 5e list only" do
    [ 0, 0.125, 0.25, 0.5, 1, 30 ].each { assert build(challenge_rating: it).valid?, "CR #{it}" }
    [ 0.3, 31, -1, 1.5, nil ].each do |rating|
      monster = build(challenge_rating: rating)
      assert_not monster.valid?, "CR #{rating.inspect}"
      assert_includes monster.errors[:challenge_rating], "is not included in the list"
    end
    # Text the decimal cast would read as a CR in the list ("1/4" as 1, "abc" as 0).
    [ "1/4", "abc" ].each do |rating|
      monster = build(challenge_rating: rating)
      assert_not monster.valid?, "CR #{rating.inspect}"
      assert_includes monster.errors[:challenge_rating], "is not a number"
    end
  end

  test "a size and a creature type from the 5e vocabulary, both required" do
    assert_not build(size: "colossal").valid?
    assert_not build(size: nil).valid?
    assert_not build(creature_type: "goblinoid").valid?
    assert_not build(creature_type: nil).valid?
    assert_includes build(creature_type: "goblinoid").tap(&:valid?).errors[:creature_type], "is not included in the list"
  end

  test "a unique, required name" do
    build.save!

    assert_includes build.tap(&:valid?).errors[:name], "has already been taken"
    assert_includes build(name: "").tap(&:valid?).errors[:name], "can't be blank"
  end

  test "its features in the order they were created" do
    monster = build.tap(&:save!)
    payload = { kind: "damage", roll: "1d4", target: "enemy" }
    %w[ zz-last aa-first ].each { monster.monster_features.create!(name: it, slug: it, effect_payload: payload) }

    assert_equal %w[ zz-last aa-first ], monster.reload.monster_features.map(&:slug)
  end

  test "hit dice are required, as NdF" do
    [ nil, "", "2d", "d6", "0d6", "2d6 + 2" ].each do |dice|
      assert_not build(hit_dice: dice).valid?, "hit dice #{dice.inspect}"
    end
    assert build(hit_dice: "33d20").valid?
  end

  test "its hit points range over its hit dice plus its CON modifier per die, never below 1" do
    assert_equal 2..12, build(hit_dice: "2d6", combatant_attributes: { constitution: 10 }).hit_points_range
    assert_equal 8..36, build(hit_dice: "4d8", combatant_attributes: { constitution: 12 }).hit_points_range
    assert_equal 1..6, build(hit_dice: "2d4", combatant_attributes: { constitution: 8 }).hit_points_range
  end

  test "rolls its maximum hit points on the given random generator" do
    monster = build(hit_dice: "4d8", combatant_attributes: { constitution: 12 })
    rolls = []
    lowest = Object.new.tap { |rng| rng.define_singleton_method(:rand) { |range| rolls << range; range.min } }
    highest = Object.new.tap { |rng| rng.define_singleton_method(:rand) { |range| range.max } }

    assert_equal 8, monster.roll_max_hit_points(lowest)
    assert_equal [ 1..8 ] * 4, rolls, "one roll per die"
    assert_equal 36, monster.roll_max_hit_points(highest)
    assert_equal 1, build(hit_dice: "2d4", combatant_attributes: { constitution: 8 }).roll_max_hit_points(lowest)
  end
end
