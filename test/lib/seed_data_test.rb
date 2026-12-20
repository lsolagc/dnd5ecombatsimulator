require "test_helper"

class SeedDataTest < ActiveSupport::TestCase
  MODELS = [ PlayerClass, ClassLevelProgression, ClassFeature, ClassFeatureUnlock, Spell, SpellSlotProgression,
             PlayerCharacter, PlayerCharacterSpell, PlayerCharacterManeuver, Monster, MonsterFeature, Gambit, Combatant, Weapon ].freeze

  test "loads the classes, progressions, features, spells and characters from db/seeds" do
    SeedData.load_all

    fighter = PlayerClass.find_by!(name: "Guerreiro")
    assert_equal 2, fighter.progression_at(5).attacks_per_action
    war_magics = fighter.class_features.where(slug: %w[ eldritch-knight-war-magic eldritch-knight-improved-war-magic ])
    assert_equal [ :unlimited, :unlimited ], war_magics.map { it.uses_at(20) }
    assert fighter.progression_at(19).grants_ability_score_improvement?

    knight = PlayerCharacter.find_by!(name: "Cavaleiro Arcano")
    assert_equal({ 1 => 2, 2 => 0, 3 => 0, 4 => 0 }, knight.spell_slots)
    assert_equal %w[ chromatic-orb fire-bolt ray-of-frost shield ], knight.spells.pluck(:slug).sort
    assert_equal "intelligence", knight.spellcasting_ability

    battle_master = PlayerCharacter.find_by!(name: "Mestre de Batalha")
    assert_equal 3, battle_master.known_maneuvers.count
    assert_equal 19, PlayerCharacter.find_by!(name: "Campeão").critical_hit_threshold
    assert_equal [ [ "Espada longa (duas mãos)", "espada-longa-duas-maos", "melee_weapon", 5, 5, "1d10", "slashing" ] ],
                 battle_master.weapons.map { it.slice(*WEAPON_FIELDS).values }
    assert_equal [ "ranged_spell", 120 ], Spell.find_by!(slug: "fire-bolt").effect_payload.values_at("attack", "range")
  end

  WEAPON_FIELDS = %w[ name slug attack_type range attack_bonus damage_dice damage_type ].freeze

  test "loads the goblin with the SRD 5.1 stat block, its scimitar and shortbow as its weapons" do
    SeedData.load_all

    goblin = Monster.find_by!(name: "Goblin")
    assert_equal [ 0.25, "small", "humanoid" ], [ goblin.challenge_rating, goblin.size, goblin.creature_type ]
    stats = goblin.combatant.slice(*%w[ armor_class max_hit_points speed proficiency_bonus ], *AbilityScores::ABILITY_SCORE_COLUMNS)
    assert_equal({ "armor_class" => 15, "max_hit_points" => 7, "speed" => 30, "proficiency_bonus" => 2, "strength" => 8, "dexterity" => 14,
                   "constitution" => 10, "intelligence" => 10, "wisdom" => 8, "charisma" => 8 }, stats)
    assert_empty goblin.defenses.to_h
    assert goblin.combatant.monster?
    assert_not_includes Combatant.player_characters, goblin.combatant

    assert_equal [
      [ "Cimitarra", "scimitar", "melee_weapon", 5, 4, "1d6 + 2", "slashing" ],
      [ "Arco Curto", "shortbow", "ranged_weapon", 80, 4, "1d6 + 2", "piercing" ]
    ], goblin.weapons.map { it.slice(*WEAPON_FIELDS).values }
    assert_equal [
      [ "Nimble Escape", "nimble-escape", { "kind" => "grants_activity", "activity" => %w[ disengage hide ], "count" => 1, "as" => "bonus_action" } ]
    ], goblin.monster_features.map { [ it.name, it.slug, it.effect_payload ] }
    assert goblin.monster_features.all?(&:valid?)
  end

  test "loads the sahuagin with the SRD 5.1 stat block, its multiattacks and its gambits" do
    SeedData.load_all

    sahuagin = Monster.find_by!(name: "Sahuagin")
    assert_equal [ 0.5, "medium", "humanoid" ], [ sahuagin.challenge_rating, sahuagin.size, sahuagin.creature_type ]
    stats = sahuagin.combatant.slice(*%w[ armor_class max_hit_points speed proficiency_bonus ], *AbilityScores::ABILITY_SCORE_COLUMNS)
    assert_equal({ "armor_class" => 12, "max_hit_points" => 22, "speed" => 30, "proficiency_bonus" => 2, "strength" => 13, "dexterity" => 11,
                   "constitution" => 12, "intelligence" => 12, "wisdom" => 13, "charisma" => 9 }, stats)
    assert_empty sahuagin.defenses.to_h

    assert_equal [
      [ "Mordida", "bite", "melee_weapon", 5, 3, "1d4 + 1", "piercing" ],
      [ "Garras", "claws", "melee_weapon", 5, 3, "1d4 + 1", "slashing" ],
      [ "Lança", "spear", "melee_weapon", 5, 3, "1d8 + 1", "piercing" ]
    ], sahuagin.weapons.map { it.slice(*WEAPON_FIELDS).values }
    assert_equal [
      [ "Mordida + Lança", "multiattack", { "kind" => "multiattack", "attacks" => %w[ bite spear ] } ],
      [ "Mordida + Garras", "multiattack-claws", { "kind" => "multiattack", "attacks" => %w[ bite claws ] } ],
      [ "Blood Frenzy", "blood-frenzy", { "kind" => "advantage", "roll" => "weapon_attack", "when" => "target_wounded" } ]
    ], sahuagin.monster_features.map { [ it.name, it.slug, it.effect_payload ] }
    assert sahuagin.monster_features.all?(&:valid?)
    assert_equal [ "Inimigo: HP < 100% → Mordida + Lança", "Inimigo: qualquer → Mordida + Lança" ], sahuagin.gambits.map(&:label)
    assert sahuagin.gambits.all?(&:enabled?)
  end

  test "a monster's gambits are replaced by its file's, and left alone when it has none" do
    SeedData.load_all
    sahuagin, goblin = Monster.find_by!(name: "Sahuagin"), Monster.find_by!(name: "Goblin")
    assert_empty goblin.gambits
    sahuagin.gambits.first.update!(enabled: false, criterion_value: 10)
    sahuagin.gambits.last.destroy!
    rule = goblin.add_gambit(target: :enemy, criterion: :lowest_hp, action_kind: :attack, weapon: goblin.weapons.first)
    assert rule.persisted?

    SeedData.load_all

    assert_equal [ [ 1, "HP < 100%", true ], [ 2, "qualquer", true ] ], sahuagin.reload.gambits.map { [ it.position, it.criterion_label, it.enabled ] }
    assert_equal [ rule ], goblin.reload.gambits
  end

  test "a monster is created once; its weapons and features are updated in place" do
    SeedData.load_all
    goblin = Monster.find_by!(name: "Goblin")
    ids = [ goblin.weapons.ids, goblin.monster_features.ids ]
    file = Tempfile.new([ "goblin", ".yml" ]).tap do |f|
      f.write(YAML.load_file(SeedData::ROOT.join("monsters/goblin.yml")).tap do
        it["challenge_rating"] = 1
        it["weapons"][0]["damage_dice"] = "1d6 + 3"
        it["features"][0]["effect_payload"]["count"] = 2
      end.to_yaml)
      f.close
    end

    SeedData.load_monster(file.path)

    assert_equal [ 1, 0.25, ids ], [ Monster.where(name: "Goblin").count, goblin.reload.challenge_rating, [ goblin.weapons.ids, goblin.monster_features.ids ] ]
    assert_equal [ "1d6 + 3", 2 ], [ goblin.weapons.first.damage_dice, goblin.monster_features.first.effect_payload["count"] ]
  end

  test "running it twice creates nothing new" do
    SeedData.load_all
    counts = MODELS.index_with(&:count)

    SeedData.load_all

    assert_equal counts, MODELS.index_with(&:count)
  end

  test "the templates are loadable" do
    templates = SeedData::ROOT.join("templates")

    SeedData.load_class(templates.join("class.yml"))
    SeedData.load_all # the character template refers to the real Guerreiro seeds
    SeedData.load_character(templates.join("character.yml"))
    SeedData.load_monster(templates.join("monster.yml"))

    assert_equal [ 3 ], ClassFeature.find_by!(slug: "conjuracao-da-subclasse").spell_slot_progressions.pluck(:level)
    assert_equal [ "Personagem de Exemplo", %w[ espada-longa arco-curto ] ], PlayerCharacter.last.then { [ it.name, it.weapons.map(&:slug) ] }
    example = Monster.find_by!(name: "Monstro de Exemplo")
    assert_equal [ %w[ bite ], %w[ fuga-agil ], [ "Inimigo: HP < 50% → Ataque: Mordida", "Inimigo: qualquer → Ataque: Mordida" ] ],
                 [ example.weapons.map(&:slug), example.monster_features.map(&:slug), example.gambits.map(&:label) ]
  end

  test "an unknown key is rejected instead of silently ignored" do
    file = Tempfile.new([ "class", ".yml" ]).tap { |f| f.write("name: X\nhit_die: d6\nfeatuers: []\n"); f.close }

    assert_raises(ArgumentError) { SeedData.load_class(file.path) }

    monster = Tempfile.new([ "monster", ".yml" ]).tap { |f| f.write("name: X\nchallenge_rating: 1\nhit_points: 9\n"); f.close }
    assert_raises(ArgumentError) { SeedData.load_monster(monster.path) }
  end

  test "every seeded monster's hit points are the average of its hit dice" do
    SeedData.load_all

    assert_equal Dir[SeedData::ROOT.join("monsters/*.yml")].size, Monster.count
    Monster.find_each do |monster|
      range = monster.hit_points_range
      assert_equal monster.max_hit_points, (range.min + range.max) / 2, "#{monster.name} (#{monster.hit_dice})"
    end
  end
end
