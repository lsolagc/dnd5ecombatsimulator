require "test_helper"

class PlayerCharacterTest < ActiveSupport::TestCase
  setup do
    fighter = player_classes(:fighter)

    [
      { level: 1, proficiency_bonus: 2, grants_ability_score_improvement: false, attacks_per_action: 1 },
      { level: 4, proficiency_bonus: 2, grants_ability_score_improvement: true, attacks_per_action: 1 },
      { level: 5, proficiency_bonus: 3, grants_ability_score_improvement: false, attacks_per_action: 2 },
      { level: 6, proficiency_bonus: 3, grants_ability_score_improvement: true, attacks_per_action: 2 }
    ].each do |attrs|
      ClassLevelProgression.find_or_create_by!(player_class: fighter, level: attrs[:level]) do |progression|
        progression.proficiency_bonus = attrs[:proficiency_bonus]
        progression.grants_ability_score_improvement = attrs[:grants_ability_score_improvement]
        progression.attacks_per_action = attrs[:attacks_per_action]
      end
    end
  end

  # proficiency_bonus

  test "proficiency_bonus falls back to 2 when no progression is defined" do
    character = player_characters(:merlin)
    assert_equal 2, character.proficiency_bonus
  end

  test "proficiency_bonus returns value from class progression" do
    character = player_characters(:thorin) # level 5 fighter
    assert_equal 3, character.proficiency_bonus
  end

  test "attacks_per_action falls back to 1 when no progression is defined" do
    character = player_characters(:merlin)
    assert_equal 1, character.attacks_per_action
  end

  test "attacks_per_action returns value from class progression" do
    character = player_characters(:thorin) # level 5 fighter
    assert_equal 2, character.attacks_per_action
  end

  test "cached class lookups follow a level or archetype change on the same instance" do
    character = player_characters(:thorin) # level 5 fighter, Champion
    assert_equal 2, character.attacks_per_action
    assert_equal 19, character.critical_hit_threshold

    character.level = 1
    assert_equal 1, character.attacks_per_action
    assert_equal 20, character.critical_hit_threshold, "Improved Critical unlocks at level 3"
    character.level = 5
    character.martial_archetype = nil
    assert_equal 20, character.critical_hit_threshold, "Improved Critical belongs to the Champion archetype"
  end

  test "each feature's effect is worked out once, however many attacks read the passives and action payloads" do
    character = player_characters(:thorin)
    second_wind = class_features(:fighter_second_wind)
    calls = 0
    count = Module.new { define_method(:effect_payload_at) { |*args| calls += 1; super(*args) } }

    character.feature_unlocks.each { |unlock| unlock.class_feature.singleton_class.prepend(count) }
    weapon = character.weapons.first
    10.times { character.weapon_attack_bonus(weapon) + character.armor_class + character.critical_hit_threshold }
    10.times { character.action_payload(second_wind) }
    once = calls

    10.times { character.weapon_damage_roll(weapon).size + character.critical_hit_threshold }
    10.times { character.action_payload(second_wind) }
    assert_equal once, calls, "the passives and action payloads are cached on the character"
    assert_operator once, :<=, 2 * character.feature_unlocks.size, "one pass for the passives, one for the action payloads"
  end

  test "reload drops cached class lookups" do
    character = player_characters(:thorin)
    assert_equal 2, character.attacks_per_action

    ClassLevelProgression.where(player_class: player_classes(:fighter), level: 5).update_all(attacks_per_action: 3)
    assert_equal 3, character.reload.attacks_per_action
  end

  # class_progression

  test "class_progression returns the correct ClassLevelProgression" do
    character = player_characters(:aragorn) # level 1 fighter
    progression = character.class_progression
    assert_not_nil progression
    assert_equal 1, progression.level
    assert_equal character.player_class, progression.player_class
  end

  test "class_progression returns nil when no record exists for the level" do
    character = player_characters(:merlin) # wizard, no progression seeded
    assert_nil character.class_progression
  end

  # Champion subclass passives

  test "critical_hit_threshold is 20 when Champion critical features are not unlocked" do
    character = player_characters(:aragorn) # level 1 fighter
    assert_equal 20, character.critical_hit_threshold
  end

  test "critical_hit_threshold is 19 when Improved Critical is unlocked" do
    character = player_characters(:thorin) # level 5 fighter
    assert_equal 19, character.critical_hit_threshold
  end

  test "critical_hit_threshold is 18 when Superior Critical is unlocked" do
    fighter = player_classes(:fighter)
    character = PlayerCharacter.create!(**armed, name: "Champion 15", level: 15, player_class: fighter,
                                         martial_archetype: class_features(:fighter_champion_archetype))

    assert_equal 18, character.critical_hit_threshold
  end

  test "passive_effect_payloads returns only turn_start passives for current level" do
    fighter = player_classes(:fighter)
    character = PlayerCharacter.create!(**armed, name: "Champion 18 Passive List", level: 18, player_class: fighter,
                                         martial_archetype: class_features(:fighter_champion_archetype))

    payloads = character.passive_effect_payloads(trigger: "turn_start")

    assert_equal 1, payloads.size
    assert_equal "champion-survivor", payloads.first["feature_slug"]
    assert_equal "turn_start", payloads.first["trigger"]
  end

  test "a passive with an effect at two levels applies once, the higher level's" do
    survivor = class_features(:fighter_champion_survivor)
    payload = survivor.class_feature_unlocks.find_by!(level: 18).effect_payload.merge("roll" => "10")
    ClassFeatureUnlock.create!(class_feature: survivor, level: 20, description: "Test: heals more.", effect_payload: payload)
    character = PlayerCharacter.create!(**armed, name: "Champion 20", level: 20, player_class: player_classes(:fighter),
                                        martial_archetype: class_features(:fighter_champion_archetype))

    assert_equal [ "10" ], character.passive_effect_payloads(trigger: "turn_start").map { |passive| passive["roll"] }

    results = Combat::Participant.new(character, hit_points: character.max_hit_points / 2 - 20).apply_turn_passives!(trigger: "turn_start")
    assert_equal [ 10 ], results.map(&:amount)
  end

  test "passive_effect_payloads returns always-on modifier payloads" do
    fighter = player_classes(:fighter)
    character = PlayerCharacter.create!(**armed, name: "Champion 15 Passive Mod", level: 15, player_class: fighter,
                                         martial_archetype: class_features(:fighter_champion_archetype))

    payloads = character.passive_effect_payloads(trigger: "always")
    modifiers = payloads.select { |payload| payload["kind"] == "modifier" }

    assert modifiers.any? { |payload| payload["value"] == 19 }
    assert modifiers.any? { |payload| payload["value"] == 18 }
  end

  # max_hit_points_input override

  test "setup_hit_points uses the override instead of the automatic calculation when present" do
    fighter = player_classes(:fighter)
    character = PlayerCharacter.create!(**armed, name: "HP Override", level: 5, player_class: fighter, max_hit_points_input: 999)

    assert_equal 999, character.reload.max_hit_points
  end

  test "setup_hit_points falls back to the automatic calculation when the override is blank" do
    fighter = player_classes(:fighter)
    character = PlayerCharacter.create!(**armed, name: "HP Auto", level: 1, player_class: fighter)

    assert_equal character.hit_points_at_level_one, character.reload.max_hit_points
  end

  test "setup_hit_points gives full HP for the level (max hit die + CON modifier at every level) when no override is given" do
    fighter = player_classes(:fighter) # d10
    character = PlayerCharacter.create!(
      name: "Full HP", level: 4, player_class: fighter,
      combatant_attributes: { constitution: 14, weapons_attributes: [ { name: "Espada", damage_dice: "1d8" } ] } # +2
    )

    assert_equal 4 * (10 + 2), character.reload.max_hit_points
  end

  # spell save DC / spell attack

  test "an Eldritch Knight's spell save DC and spell attack bonus use Intelligence and proficiency" do
    character = PlayerCharacter.create!(
      name: "EK Casting", level: 5, player_class: player_classes(:fighter),
      martial_archetype: class_features(:fighter_eldritch_knight_archetype),
      combatant_attributes: { intelligence: 16, weapons_attributes: [ { name: "Espada", damage_dice: "1d8" } ] } # +3, proficiency +3 at level 5
    )

    assert_equal 14, character.spell_save_dc # 8 + 3 + 3
    assert_equal 6, character.spell_attack_bonus # 3 + 3
  end

  test "spell save DC and spell attack bonus raise for a character with no spellcasting ability" do
    champion = player_characters(:champion_seven)

    assert_raises(RuntimeError) { champion.spell_save_dc }
    assert_raises(RuntimeError) { champion.spell_attack_bonus }
  end

  test "updating max_hit_points_input persists the override on the associated combatant" do
    character = player_characters(:aragorn)

    character.update!(max_hit_points_input: 42)

    assert_equal 42, PlayerCharacter.includes(:combatant).find(character.id).max_hit_points
  end

  test "max_hit_points_input rejects zero, negative, non-integer, and values above the Postgres integer ceiling" do
    fighter = player_classes(:fighter)

    [ 0, -1, 1.5, PlayerCharacter::MAX_HIT_POINTS_INPUT_CEILING + 1 ].each do |bad_value|
      character = PlayerCharacter.new(name: "Bad HP", level: 1, player_class: fighter, max_hit_points_input: bad_value)
      assert_not character.valid?, "expected #{bad_value.inspect} to be invalid"
      assert_includes character.errors.attribute_names, :max_hit_points_input
    end
  end

  test "max_hit_points_input allows a blank value" do
    fighter = player_classes(:fighter)
    character = PlayerCharacter.new(**armed, name: "Blank HP", level: 1, player_class: fighter)

    assert character.valid?
  end

  test "its gambit actions offer Ataque, and one per weapon only when it has more than one" do
    thorin = player_characters(:thorin)
    assert_equal [ "Ataque" ], thorin.gambit_actions.select(&:action_attack?).map(&:action_label)

    thorin.weapons.create!(name: "Arco", attack_type: :ranged_weapon, range: 80, damage_dice: "1d6")

    assert_equal [ "Ataque", "Ataque: Arma", "Ataque: Arco" ], thorin.reload.gambit_actions.select(&:action_attack?).map(&:action_label)
  end

  test "a character needs a weapon, with or without a combatant" do
    [ {}, { combatant_attributes: { armor_class: 12 } } ].each do |attributes|
      character = PlayerCharacter.new(name: "Desarmado", level: 1, player_class: player_classes(:fighter), **attributes)

      assert_equal [ "O personagem precisa de ao menos uma arma" ], character.tap(&:valid?).errors[:base], attributes.inspect
    end
  end

  # basic attack configuration

  test "armor_class is the sheet's final value: Fighting Style: Defense adds nothing on top" do
    character = player_characters(:fighter_defender)

    assert_equal 17, character.armor_class
    assert_equal character.combatant.armor_class, character.armor_class
  end

  test "armor_class and weapon_attack_bonus add a passive modifier a feature declares" do
    character = player_characters(:fighter_defender)
    ClassFeatureUnlock.create!(class_feature: class_features(:fighter_fighting_style_defense), level: 2, description: "Test.",
                               effect_payload: { kind: "modifier", trigger: "always", modifier: "armor_class", value: 1 })
    ClassFeatureUnlock.create!(class_feature: class_features(:fighter_second_wind), level: 2, description: "Test.",
                               effect_payload: { kind: "modifier", trigger: "always", modifier: "attack_bonus", value: 2 })
    character.level = 2

    assert_equal character.combatant.armor_class + 1, character.armor_class
    weapon = character.weapons.first
    assert_equal weapon.attack_bonus + 2, character.weapon_attack_bonus(weapon)
  end

  test "armor_class has no bonus without a chosen fighting style" do
    character = player_characters(:aragorn)

    assert_equal character.combatant.armor_class, character.armor_class
  end

  # Spellcasting

  test "spellcasting_feature returns the class feature that grants spellcasting" do
    merlin = player_characters(:merlin)
    assert_equal "spellcasting", merlin.spellcasting_feature.slug
  end

  test "spellcasting_feature is nil for a class with no spellcasting-granting feature" do
    aragorn = player_characters(:aragorn)
    assert_nil aragorn.spellcasting_feature
  end

  test "spell_slots reads from the matching SpellSlotProgression" do
    merlin = player_characters(:merlin)
    assert_equal({ 1 => 2, 2 => 0, 3 => 0, 4 => 0 }, merlin.spell_slots)
  end

  test "spell_slots is empty when the character has no spellcasting feature" do
    aragorn = player_characters(:aragorn)
    assert_equal({}, aragorn.spell_slots)
  end

  test "gambit_actions are the character's turn actions, as unsaved gambits in select order" do
    second_wind, surge = class_features(:fighter_second_wind), class_features(:fighter_action_surge)

    aragorn_actions = player_characters(:aragorn).gambit_actions
    assert_equal [ [ "Ataque", "attack" ], [ "Second Wind", "class_feature:#{second_wind.id}" ] ],
      aragorn_actions.map { |action| [ action.action_label, action.action_choice ] }, "Action Surge unlocks at level 2"
    assert aragorn_actions.none?(&:persisted?)
    assert_equal [ "Ataque", "Second Wind", "Action Surge" ], player_characters(:thorin).gambit_actions.map(&:action_label)

    battle_master = player_characters(:battle_master_seven)
    assert_equal [ "Ataque", "Second Wind", "Action Surge", "Maneuver: Distracting Strike", "Maneuver: Precision Attack" ],
      battle_master.gambit_actions.map(&:action_label), "features of one unlock level by name"
    player_character_maneuvers(:battle_master_seven_distracting_strike).destroy!
    battle_master.reload
    assert_equal [ "Ataque", "Second Wind", "Action Surge", "Maneuver: Precision Attack" ],
      battle_master.gambit_actions.map(&:action_label), "only known maneuvers"

    spell_actions = player_characters(:eldritch_knight_seven).gambit_actions.select(&:action_spell?)
    assert_equal [ spells(:fire_bolt), spells(:chromatic_orb), spells(:magic_missile) ].map { |spell| [ spell.name, "spell:#{spell.id}" ] },
      spell_actions.map { |action| [ action.action_label, action.action_choice ] }, "known spells with an effect (Shield has none)"
  end
end
