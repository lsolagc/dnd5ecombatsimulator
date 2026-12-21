require "test_helper"

class ClassFeatureUnlockTest < ActiveSupport::TestCase
  setup do
    @feature = class_features(:fighter_action_surge)
  end

  test "valid unlock" do
    unlock = ClassFeatureUnlock.new(
      class_feature: @feature,
      level: 9,
      uses: 1,
      description: "Still one use at this level."
    )

    assert unlock.valid?
  end

  test "invalid level outside 1..20" do
    [ 0, 21, -3 ].each do |bad_level|
      unlock = ClassFeatureUnlock.new(class_feature: @feature, level: bad_level)
      assert_not unlock.valid?, "Expected level #{bad_level} to be invalid"
    end
  end

  test "level unique per class feature" do
    duplicate = ClassFeatureUnlock.new(
      class_feature: @feature,
      level: class_feature_unlocks(:action_surge_level_2).level
    )

    assert_not duplicate.valid?
    assert_includes duplicate.errors[:level], "has already been taken"
  end

  test "uses are a number from 1 up or unlimited" do
    errors = ->(uses) { ClassFeatureUnlock.new(class_feature: @feature, level: 4, uses:).tap(&:valid?).errors[:uses] }

    assert_equal [ "must be greater than or equal to 1" ], errors.(0)
    assert_equal [ "must be greater than or equal to 1" ], errors.(-1)
    assert_equal [ "is not a number" ], errors.("ilimitado")
    assert_empty errors.("unlimited")
    assert_empty errors.(1)
  end

  test "a number and unlimited replace each other" do
    unlock = class_feature_unlocks(:second_wind_level_1) # one use
    read = -> { unlock.reload.then { [ it.uses, it.unlimited_uses ] } }

    unlock.update!(uses: "unlimited")
    assert_equal [ nil, true ], read.call
    unlock.update!(uses: 2)
    assert_equal [ 2, false ], read.call
  end

  test "every effect kind says whether the player decides to use it" do
    unclassified = ClassFeatureUnlock::EFFECT_KINDS.reject { |_kind, spec| spec[:voluntary].in?([ true, false ]) }

    assert_empty unclassified.keys, "declare voluntary: in ClassFeatureUnlock::EFFECT_KINDS (.okf/ubiquitous-language.md)"
  end

  test "a voluntary feature without uses in force is refused; an automatic one needs none" do
    heal = { kind: "heal", roll: "1d8", target: "self" }
    voluntary = [ heal, { kind: "damage", roll: "1d8", target: "enemy" }, { kind: "extra_action" }, { kind: "reroll", roll: "saving_throw", when: "failed" },
                  { kind: "grants_activity", activity: "weapon_attack", count: 1, as: "bonus_action" }, { kind: "resource_pool" } ]
    automatic = [ nil, heal.merge(trigger: "turn_start"), { kind: "modifier", modifier: "damage_bonus", value: 2 },
                  { kind: "rider", event: "weapon_hit", applies: "disadvantage_on_next_save", against: "own_spells", ends: "source_turn_end" } ]
    errors = ->(effect_payload, **uses) { new_feature.class_feature_unlocks.new(level: 4, effect_payload:, **uses).tap(&:valid?).errors[:uses] }

    voluntary.each do |payload|
      assert_equal [ "must be declared at level 4 of test-feature: a number, a formula or unlimited" ], errors.(payload), payload
      [ { uses: 1 }, { uses: "unlimited" }, { uses_formula: "proficiency_bonus" } ].each { assert_empty errors.(payload, **it), payload }
    end
    automatic.each { assert_empty errors.(it), it }
  end

  test "the uses and the effect in force count, inherited from lower levels only" do
    feature = new_feature
    heal = { kind: "heal", roll: "1d8", target: "self" }
    unlock = ->(level, **attrs) { feature.class_feature_unlocks.new(level:, description: "Test", **attrs) }

    unlock.(10, uses: 1).save!
    assert_not unlock.(5, effect_payload: heal).valid?, "the uses come only at level 10"
    unlock.(1, uses: 1).save!
    unlock.(5, effect_payload: heal).save!
    assert feature.class_feature_unlocks.find_by!(level: 10).valid?

    feature.class_feature_unlocks.find_by!(level: 1).destroy!
    assert_not unlock.(7).valid?, "the effect inherited from level 5 has no uses left to inherit"
  end

  test "a feature that spends a pool of its class needs no uses, from the level the pool has them" do
    pool = new_feature(slug: "test-pool", resource_name: "Test Points")
    pool.class_feature_unlocks.create!(level: 3, uses: 4, effect_payload: { kind: "resource_pool" })
    heal = { kind: "heal", roll: "1d8", target: "self" }
    valid = ->(level: 3, **attrs) { new_feature(**attrs).class_feature_unlocks.new(level:, effect_payload: heal).valid? }

    assert valid.(resource_name: "Test Points"), "not only attacks"
    assert_not valid.(resource_name: "Test Points", level: 2)
    assert_not valid.(resource_name: "Test Pionts")
    assert_not valid.(resource_name: "Test Points", player_class: player_classes(:wizard))
    assert_not valid.(resource_name: "Second Wind"), "a feature of that resource that is not a pool"
  end

  test "every fixture unlock obeys the rules" do
    assert_empty ClassFeatureUnlock.all.reject(&:valid?).map { [ it.class_feature.slug, it.level, it.errors.full_messages ] }
  end

  test "an effect payload must be of a known kind and carry its kind's fields, with the values it accepts" do
    error_for = ->(payload) { ClassFeatureUnlock.new(class_feature: @feature, level: 4, effect_payload: payload).tap(&:valid?).errors[:effect_payload] }
    war_magic = { kind: "grants_activity", activity: "weapon_attack", count: 1, as: "bonus_action", after: { cast_with_action: "cantrip" } }

    assert_empty error_for.(war_magic)
    assert_empty error_for.({ kind: "extra_action" })
    assert_equal [ "has an unknown kind: \"teleport\"" ], error_for.({ kind: "teleport" })
    assert_equal [ "has an unknown kind: nil" ], error_for.({ roll: "1d6" })
    assert_equal [ "has an unknown kind: \"multiattack\"" ], error_for.({ kind: "multiattack", attacks: %w[ bite ] }), "a monster's only"
    assert_equal [ "has an unknown kind: \"advantage\"" ], error_for.({ kind: "advantage", roll: "weapon_attack", when: "target_wounded" }), "a monster's only"
    eldritch_strike = { kind: "rider", event: "weapon_hit", applies: "disadvantage_on_next_save", against: "own_spells", ends: "source_next_turn_end" }
    assert_empty error_for.(eldritch_strike)
    assert_equal [ "is missing against" ], error_for.(eldritch_strike.except(:against))
    assert_equal [ "is missing ends" ], error_for.(eldritch_strike.except(:ends)), "a rider declares how long its status lasts"
    assert_equal [ "ends must be one of #{Combat::Status::ENDS.join(', ')}" ], error_for.(eldritch_strike.merge(ends: "end_of_round"))
    assert_equal [ "is missing after.cast_with_action" ], error_for.(war_magic.merge(after: {}))
    assert_equal [ "after.cast_with_action must be one of cantrip, any_spell" ], error_for.(war_magic.merge(after: { cast_with_action: "ritual" }))
    assert_equal [ "as must be one of action, bonus_action, reaction" ], error_for.(war_magic.merge(as: "free"))
    assert_equal [ "count must be an integer of at least 1" ], error_for.(war_magic.merge(count: "1"))
    assert_equal [ "count must be an integer of at least 1" ], error_for.(war_magic.merge(count: 0)), "a grant of no activity grants nothing"
    assert_equal [ "after must be an object" ], error_for.(war_magic.merge(after: "cantrip"))
    activity_error = [ "activity must be one of weapon_attack, disengage, hide, or a list of them" ]
    assert_empty error_for.(war_magic.except(:after).merge(activity: %w[ disengage hide ])), "Nimble Escape: one of a list, after optional"
    assert_equal activity_error, error_for.(war_magic.merge(activity: "fly"))
    assert_equal activity_error, error_for.(war_magic.merge(activity: %w[ hide fly ]))
    assert_equal activity_error, error_for.(war_magic.merge(activity: [])), "a grant of no activity grants nothing"
    spell_attack = { kind: "damage", attack: "ranged_spell", range: 120, attack_bonus: 4, roll: "1d6 + 2", target: "enemy" }
    assert_empty error_for.(spell_attack)
    assert_equal [ "attack_bonus must be of type integer" ], error_for.(spell_attack.merge(attack_bonus: "4"))
    assert_equal [ "attack_bonus must be of type integer" ], error_for.(spell_attack.merge(attack_bonus: 4.5))
    assert_equal [ "is missing range" ], error_for.(spell_attack.except(:range))
    assert_equal [ "has an unknown field trigger" ], error_for.({ kind: "extra_action", trigger: "always" }), "a kind of its own is never a passive"
    assert_equal [ "is missing roll" ], error_for.({ kind: "heal", target: "self" })
  end

  test "a maneuver's statuses are a list of objects with exactly a kind and an end from Combat::Status's vocabulary" do
    error_for = ->(payload) { ClassFeatureUnlock.new(class_feature: @feature, level: 4, effect_payload: payload).tap(&:valid?).errors[:effect_payload] }
    maneuver = { kind: "damage", roll: "1d8", target: "enemy", applies_to: "weapon_attack" }
    mark = { kind: "next_attack_advantage", ends: "source_turn_start" }

    assert_empty error_for.(maneuver.merge(statuses: [ mark ]))
    assert_empty error_for.(maneuver.merge(statuses: []))
    assert_equal [ "has an unknown field debuff" ], error_for.(maneuver.merge(debuff: "next_attack_advantage")), "debuff left the vocabulary"
    assert_equal [ "statuses must be a list" ], error_for.(maneuver.merge(statuses: mark))
    assert_equal [ "statuses[0] must be an object" ], error_for.(maneuver.merge(statuses: [ "next_attack_advantage" ]))
    assert_equal [ "statuses[1].kind must be one of #{Combat::Status::KINDS.join(', ')}" ], error_for.(maneuver.merge(statuses: [ mark, mark.merge(kind: "stunned") ]))
    assert_equal [ "statuses[0].ends must be one of #{Combat::Status::ENDS.join(', ')}" ], error_for.(maneuver.merge(statuses: [ mark.merge(ends: "end_of_round") ]))
    assert_equal [ "is missing statuses[0].ends" ], error_for.(maneuver.merge(statuses: [ mark.except(:ends) ]))
    assert_equal [ "has an unknown field statuses[0].rounds" ], error_for.(maneuver.merge(statuses: [ mark.merge(rounds: 1) ]))
    [ "stunned", "next_attack_advantage" ].each do |status|
      assert_equal [ "applies must be one of disadvantage_on_next_save" ],
        error_for.({ kind: "rider", event: "weapon_hit", applies: status, against: "own_spells", ends: "source_next_turn_end" }), "a rider applies only what the engine runs on a hit"
    end
  end

  test "a save is exactly an ability, a dc from 1 to 30 or spell, and an on_success of half or negate" do
    error_for = ->(payload) { ClassFeatureUnlock.new(class_feature: @feature, level: 4, effect_payload: payload).tap(&:valid?).errors[:effect_payload] }
    save = { ability: "dexterity", dc: 15, on_success: "half" }
    with_save = ->(changes) { { kind: "damage", roll: "1d6", target: "enemy", save: save.merge(changes) } }

    assert_empty error_for.(with_save.({}))
    assert_empty error_for.(with_save.(dc: "spell", on_success: "negate"))
    assert_empty error_for.({ kind: "heal", roll: "1d6", target: "ally", save: save.merge(dc: 30) })
    assert_equal [ "is missing save.ability" ], error_for.(with_save.({}).merge(save: save.except(:ability)))
    assert_equal [ "is missing save.dc" ], error_for.(with_save.({}).merge(save: save.except(:dc)))
    assert_equal [ "is missing save.on_success" ], error_for.(with_save.({}).merge(save: save.except(:on_success)))
    assert_equal [ "save.ability must be one of #{AbilityScores::ABILITY_SCORE_COLUMNS.join(', ')}" ], error_for.(with_save.(ability: "dex"))
    [ 0, 31, "10", "Spell", 10.5 ].each do |dc|
      assert_equal [ "save.dc must be an integer from 1 to 30 or spell" ], error_for.(with_save.(dc:)), "dc #{dc.inspect}"
    end
    assert_equal [ "save.on_success must be one of half, negate" ], error_for.(with_save.(on_success: "halff")), "a typo would deal full damage"
    assert_equal [ "save must be an object" ], error_for.(with_save.({}).merge(save: "dexterity"))
  end

  test "a reroll names the roll it rerolls and when, from the vocabulary only" do
    error_for = ->(payload) { ClassFeatureUnlock.new(class_feature: @feature, level: 4, effect_payload: payload).tap(&:valid?).errors[:effect_payload] }

    assert_empty error_for.({ kind: "reroll", roll: "saving_throw", when: "failed" })
    assert_equal [ "is missing roll" ], error_for.({ kind: "reroll", when: "failed" })
    assert_equal [ "is missing when" ], error_for.({ kind: "reroll", roll: "saving_throw" })
    assert_equal [ "roll must be one of saving_throw" ], error_for.({ kind: "reroll", roll: "attack_roll", when: "failed" })
    assert_equal [ "when must be one of failed" ], error_for.({ kind: "reroll", roll: "saving_throw", when: "natural_1" })
    assert_equal [ "has an unknown field trigger" ], error_for.({ kind: "reroll", roll: "saving_throw", when: "failed", trigger: "always" })
    assert_equal [ "has an unknown kind: \"reroll_save\"" ], error_for.({ kind: "reroll_save", when: "failed" })
  end

  test "every fixture and seed unlock fits the effect vocabulary" do
    SeedData.load_all

    assert_empty ClassFeatureUnlock.includes(:class_feature).reject(&:valid?).map { |unlock| "#{unlock.class_feature.slug} #{unlock.level}: #{unlock.errors.full_messages}" }
  end

  private

    def new_feature(slug: "test-feature", player_class: @feature.player_class, **attrs)
      ClassFeature.where(slug:).destroy_all
      ClassFeature.create!(player_class:, name: "Test", slug:, description: "Test", **attrs)
    end
end
