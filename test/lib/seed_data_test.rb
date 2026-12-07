require "test_helper"

class SeedDataTest < ActiveSupport::TestCase
  MODELS = [ PlayerClass, ClassLevelProgression, ClassFeature, ClassFeatureUnlock, Spell, SpellSlotProgression,
             PlayerCharacter, PlayerCharacterSpell, PlayerCharacterManeuver, Monster, MonsterFeature, Combatant ].freeze

  test "loads the classes, progressions, features, spells and characters from db/seeds" do
    SeedData.load_all

    fighter = PlayerClass.find_by!(name: "Guerreiro")
    assert_equal 2, fighter.progression_at(5).attacks_per_action
    assert fighter.progression_at(19).grants_ability_score_improvement?

    knight = PlayerCharacter.find_by!(name: "Cavaleiro Arcano")
    assert_equal({ 1 => 2, 2 => 0, 3 => 0, 4 => 0 }, knight.spell_slots)
    assert_equal %w[ chromatic-orb fire-bolt ray-of-frost shield ], knight.spells.pluck(:slug).sort
    assert_equal "intelligence", knight.spellcasting_ability

    battle_master = PlayerCharacter.find_by!(name: "Mestre de Batalha")
    assert_equal 3, battle_master.known_maneuvers.count
    assert_equal 19, PlayerCharacter.find_by!(name: "Campeão").critical_hit_threshold
  end

  test "loads the goblin with the SRD 5.1 stat block, its attacks in its features" do
    SeedData.load_all

    goblin = Monster.find_by!(name: "Goblin")
    assert_equal [ 0.25, "small", "humanoid" ], [ goblin.challenge_rating, goblin.size, goblin.creature_type ]
    stats = goblin.combatant.slice(*%w[ armor_class max_hit_points speed proficiency_bonus ], *AbilityScores::ABILITY_SCORE_COLUMNS)
    assert_equal({ "armor_class" => 15, "max_hit_points" => 7, "speed" => 30, "proficiency_bonus" => 2, "strength" => 8, "dexterity" => 14,
                   "constitution" => 10, "intelligence" => 10, "wisdom" => 8, "charisma" => 8 }, stats)
    assert_empty goblin.defenses.to_h
    assert goblin.combatant.monster?
    assert_not_includes Combatant.player_characters, goblin.combatant

    weapon = ->(damage_type) { { "kind" => "damage", "attack" => "weapon", "attack_bonus" => 4, "roll" => "1d6 + 2", "damage_type" => damage_type, "target" => "enemy" } }
    assert_equal [
      [ "Cimitarra", "scimitar", weapon.("slashing") ],
      [ "Arco Curto", "shortbow", weapon.("piercing") ],
      [ "Nimble Escape", "nimble-escape", { "kind" => "grants_activity", "activity" => %w[ disengage hide ], "count" => 1, "as" => "bonus_action" } ]
    ], goblin.monster_features.map { [ it.name, it.slug, it.effect_payload ] }
    assert goblin.monster_features.all?(&:valid?)
  end

  test "loads the sahuagin with the SRD 5.1 stat block, its multiattack the bite and the spear" do
    SeedData.load_all

    sahuagin = Monster.find_by!(name: "Sahuagin")
    assert_equal [ 0.5, "medium", "humanoid" ], [ sahuagin.challenge_rating, sahuagin.size, sahuagin.creature_type ]
    stats = sahuagin.combatant.slice(*%w[ armor_class max_hit_points speed proficiency_bonus ], *AbilityScores::ABILITY_SCORE_COLUMNS)
    assert_equal({ "armor_class" => 12, "max_hit_points" => 22, "speed" => 30, "proficiency_bonus" => 2, "strength" => 13, "dexterity" => 11,
                   "constitution" => 12, "intelligence" => 12, "wisdom" => 13, "charisma" => 9 }, stats)
    assert_empty sahuagin.defenses.to_h

    weapon = ->(roll, damage_type) { { "kind" => "damage", "attack" => "weapon", "attack_bonus" => 3, "roll" => roll, "damage_type" => damage_type, "target" => "enemy" } }
    assert_equal [
      [ "Mordida", "bite", weapon.("1d4 + 1", "piercing") ],
      [ "Garras", "claws", weapon.("1d4 + 1", "slashing") ],
      [ "Lança", "spear", weapon.("1d8 + 1", "piercing") ],
      [ "Ataque Múltiplo", "multiattack", { "kind" => "multiattack", "attacks" => %w[ bite spear ] } ],
      [ "Blood Frenzy", "blood-frenzy", { "kind" => "advantage", "roll" => "weapon_attack", "when" => "target_wounded" } ]
    ], sahuagin.monster_features.map { [ it.name, it.slug, it.effect_payload ] }
    assert sahuagin.monster_features.all?(&:valid?)
  end

  test "a monster is created once; its features are updated in place" do
    SeedData.load_all
    goblin = Monster.find_by!(name: "Goblin")
    ids = goblin.monster_features.ids
    file = Tempfile.new([ "goblin", ".yml" ]).tap do |f|
      f.write(YAML.load_file(SeedData::ROOT.join("monsters/goblin.yml")).tap { it["challenge_rating"] = 1; it["features"][0]["effect_payload"]["roll"] = "1d6 + 3" }.to_yaml)
      f.close
    end

    SeedData.load_monster(file.path)

    assert_equal [ 1, 0.25, ids ], [ Monster.where(name: "Goblin").count, goblin.reload.challenge_rating, goblin.monster_features.ids ]
    assert_equal "1d6 + 3", goblin.monster_features.first.effect_payload["roll"]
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
    assert_equal "Personagem de Exemplo", PlayerCharacter.last.name
    assert_equal %w[ bite fuga-agil ], Monster.find_by!(name: "Monstro de Exemplo").monster_features.map(&:slug)
  end

  test "an unknown key is rejected instead of silently ignored" do
    file = Tempfile.new([ "class", ".yml" ]).tap { |f| f.write("name: X\nhit_die: d6\nfeatuers: []\n"); f.close }

    assert_raises(ArgumentError) { SeedData.load_class(file.path) }

    monster = Tempfile.new([ "monster", ".yml" ]).tap { |f| f.write("name: X\nchallenge_rating: 1\nhit_dice: 2d6\n"); f.close }
    assert_raises(ArgumentError) { SeedData.load_monster(monster.path) }
  end
end
