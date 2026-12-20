# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_20_230059) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "class_feature_unlocks", force: :cascade do |t|
    t.bigint "class_feature_id", null: false
    t.integer "level", null: false
    t.integer "action_type"
    t.integer "recharge_type"
    t.integer "uses"
    t.string "uses_formula"
    t.string "resource_name"
    t.text "description"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "effect_payload"
    t.boolean "unlimited_uses", default: false, null: false
    t.index ["class_feature_id", "level"], name: "index_class_feature_unlocks_on_class_feature_id_and_level", unique: true
    t.index ["class_feature_id"], name: "index_class_feature_unlocks_on_class_feature_id"
  end

  create_table "class_features", force: :cascade do |t|
    t.bigint "player_class_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description", null: false
    t.integer "feature_type", default: 0, null: false
    t.integer "action_type", default: 0, null: false
    t.string "resource_name"
    t.integer "recharge_type", default: 0, null: false
    t.boolean "grants_spellcasting", default: false, null: false
    t.string "source_book", default: "PHB 2014", null: false
    t.string "source_reference"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "subclass_marker_id"
    t.integer "spellcasting_ability"
    t.index ["player_class_id", "slug"], name: "index_class_features_on_player_class_id_and_slug", unique: true
    t.index ["player_class_id"], name: "index_class_features_on_player_class_id"
    t.index ["subclass_marker_id"], name: "index_class_features_on_subclass_marker_id"
  end

  create_table "class_level_progressions", force: :cascade do |t|
    t.bigint "player_class_id", null: false
    t.integer "level", null: false
    t.integer "proficiency_bonus", null: false
    t.boolean "grants_ability_score_improvement", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "attacks_per_action", default: 1, null: false
    t.index ["player_class_id", "level"], name: "index_class_level_progressions_on_player_class_id_and_level", unique: true
    t.index ["player_class_id"], name: "index_class_level_progressions_on_player_class_id"
  end

  create_table "combatants", force: :cascade do |t|
    t.integer "armor_class", default: 10, null: false
    t.integer "strength", default: 10, null: false
    t.integer "dexterity", default: 10, null: false
    t.integer "constitution", default: 10, null: false
    t.integer "intelligence", default: 10, null: false
    t.integer "wisdom", default: 10, null: false
    t.integer "charisma", default: 10, null: false
    t.integer "speed", default: 30, null: false
    t.integer "proficiency_bonus", default: 2, null: false
    t.jsonb "vulnerabilities", default: {"conditions" => {"fear" => false, "stun" => false, "charm" => false, "prone" => false, "grapple" => false, "deafness" => false, "blindness" => false, "paralysis" => false, "poisoning" => false, "restraint" => false, "exhaustion" => false, "invisibility" => false, "petrification" => false, "incapacitation" => false, "unconsciousness" => false}, "damage_types" => {"acid" => false, "cold" => false, "fire" => false, "force" => false, "poison" => false, "psychic" => false, "radiant" => false, "thunder" => false, "necrotic" => false, "piercing" => false, "slashing" => false, "lightning" => false, "bludgeoning" => false}}
    t.jsonb "resistances", default: {"conditions" => {"fear" => false, "stun" => false, "charm" => false, "prone" => false, "grapple" => false, "deafness" => false, "blindness" => false, "paralysis" => false, "poisoning" => false, "restraint" => false, "exhaustion" => false, "invisibility" => false, "petrification" => false, "incapacitation" => false, "unconsciousness" => false}, "damage_types" => {"acid" => false, "cold" => false, "fire" => false, "force" => false, "poison" => false, "psychic" => false, "radiant" => false, "thunder" => false, "necrotic" => false, "piercing" => false, "slashing" => false, "lightning" => false, "bludgeoning" => false}}
    t.jsonb "immunities", default: {"conditions" => {"fear" => false, "stun" => false, "charm" => false, "prone" => false, "grapple" => false, "deafness" => false, "blindness" => false, "paralysis" => false, "poisoning" => false, "restraint" => false, "exhaustion" => false, "invisibility" => false, "petrification" => false, "incapacitation" => false, "unconsciousness" => false}, "damage_types" => {"acid" => false, "cold" => false, "fire" => false, "force" => false, "poison" => false, "psychic" => false, "radiant" => false, "thunder" => false, "necrotic" => false, "piercing" => false, "slashing" => false, "lightning" => false, "bludgeoning" => false}}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "combatable_type", null: false
    t.bigint "combatable_id", null: false
    t.integer "max_hit_points", default: 1, null: false
    t.index ["combatable_type", "combatable_id"], name: "index_combatants_on_combatable"
  end

  create_table "gambit_presets", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_gambit_presets_on_lower_name", unique: true
  end

  create_table "gambits", force: :cascade do |t|
    t.string "owner_type", null: false
    t.bigint "owner_id", null: false
    t.integer "position", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "target", null: false
    t.integer "criterion", null: false
    t.integer "criterion_value"
    t.integer "action_kind", null: false
    t.bigint "class_feature_id"
    t.bigint "spell_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "monster_feature_id"
    t.bigint "weapon_id"
    t.index ["class_feature_id"], name: "index_gambits_on_class_feature_id"
    t.index ["monster_feature_id"], name: "index_gambits_on_monster_feature_id"
    t.index ["spell_id"], name: "index_gambits_on_spell_id"
    t.index ["weapon_id"], name: "index_gambits_on_weapon_id"
    t.check_constraint "\"position\" >= 1", name: "gambits_position_range"
    t.check_constraint "action_kind >= 0 AND action_kind <= 3 AND (class_feature_id IS NOT NULL) = (action_kind = 1) AND (spell_id IS NOT NULL) = (action_kind = 2) AND (monster_feature_id IS NOT NULL) = (action_kind = 3)", name: "gambits_action_consistency"
    t.check_constraint "weapon_id IS NULL OR action_kind = 0", name: "gambits_weapon_only_on_attack"
    t.unique_constraint ["owner_type", "owner_id", "position"], deferrable: :deferred, name: "gambits_owner_position_unique"
  end

  create_table "monster_features", force: :cascade do |t|
    t.bigint "monster_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.jsonb "effect_payload", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["monster_id", "slug"], name: "index_monster_features_on_monster_id_and_slug", unique: true
  end

  create_table "monsters", force: :cascade do |t|
    t.string "name", null: false
    t.decimal "challenge_rating", precision: 6, scale: 3, null: false
    t.integer "size", null: false
    t.integer "creature_type", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "hit_dice"
    t.index ["name"], name: "index_monsters_on_name", unique: true
  end

  create_table "player_character_maneuvers", force: :cascade do |t|
    t.bigint "player_character_id", null: false
    t.bigint "maneuver_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["maneuver_id"], name: "index_player_character_maneuvers_on_maneuver_id"
    t.index ["player_character_id", "maneuver_id"], name: "index_pc_maneuvers_on_character_and_maneuver", unique: true
    t.index ["player_character_id"], name: "index_player_character_maneuvers_on_player_character_id"
  end

  create_table "player_character_spells", force: :cascade do |t|
    t.bigint "player_character_id", null: false
    t.bigint "spell_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["player_character_id", "spell_id"], name: "index_pc_spells_on_character_and_spell", unique: true
    t.index ["player_character_id"], name: "index_player_character_spells_on_player_character_id"
    t.index ["spell_id"], name: "index_player_character_spells_on_spell_id"
  end

  create_table "player_characters", force: :cascade do |t|
    t.string "name", null: false
    t.integer "level", default: 1
    t.bigint "player_class_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "martial_archetype_id"
    t.bigint "fighting_style_id"
    t.index ["fighting_style_id"], name: "index_player_characters_on_fighting_style_id"
    t.index ["martial_archetype_id"], name: "index_player_characters_on_martial_archetype_id"
    t.index ["player_class_id"], name: "index_player_characters_on_player_class_id"
  end

  create_table "player_classes", force: :cascade do |t|
    t.string "name"
    t.integer "hit_die", default: 0, null: false
    t.text "description"
    t.integer "spellcasting_modifier"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "simulation_batches", force: :cascade do |t|
    t.bigint "party_one_ids", default: [], null: false, array: true
    t.bigint "party_two_ids", default: [], null: false, array: true
    t.jsonb "combatant_settings", default: {}, null: false
    t.integer "requested_count", null: false
    t.bigint "seed"
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "progress_broadcast_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "gambit_settings", default: {}, null: false
  end

  create_table "simulation_runs", force: :cascade do |t|
    t.bigint "simulation_batch_id", null: false
    t.bigint "seed", null: false
    t.float "elapsed_ms", null: false
    t.string "winning_party"
    t.string "outcome", null: false
    t.integer "healing_done", default: 0, null: false
    t.integer "healing_wasted", default: 0, null: false
    t.integer "max_round_damage", default: 0, null: false
    t.jsonb "result", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["simulation_batch_id"], name: "index_simulation_runs_on_simulation_batch_id"
  end

  create_table "spell_slot_progressions", force: :cascade do |t|
    t.bigint "class_feature_id", null: false
    t.integer "level", null: false
    t.integer "cantrips_known", default: 0, null: false
    t.integer "spells_known", default: 0, null: false
    t.integer "spell_slots_1", default: 0, null: false
    t.integer "spell_slots_2", default: 0, null: false
    t.integer "spell_slots_3", default: 0, null: false
    t.integer "spell_slots_4", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["class_feature_id", "level"], name: "index_spell_slot_progressions_on_class_feature_id_and_level", unique: true
    t.index ["class_feature_id"], name: "index_spell_slot_progressions_on_class_feature_id"
  end

  create_table "spells", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.integer "level", null: false
    t.string "school", null: false
    t.text "description", null: false
    t.text "notes"
    t.jsonb "effect_payload"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_spells_on_slug", unique: true
  end

  create_table "weapons", force: :cascade do |t|
    t.bigint "combatant_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.integer "attack_type", default: 0, null: false
    t.integer "range", default: 5, null: false
    t.integer "attack_bonus", default: 0, null: false
    t.string "damage_dice", null: false
    t.string "damage_type", default: "bludgeoning", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["combatant_id", "slug"], name: "index_weapons_on_combatant_id_and_slug", unique: true
    t.index ["combatant_id"], name: "index_weapons_on_combatant_id"
  end

  add_foreign_key "class_feature_unlocks", "class_features"
  add_foreign_key "class_features", "class_features", column: "subclass_marker_id"
  add_foreign_key "class_features", "player_classes"
  add_foreign_key "class_level_progressions", "player_classes"
  add_foreign_key "gambits", "class_features"
  add_foreign_key "gambits", "monster_features"
  add_foreign_key "gambits", "spells"
  add_foreign_key "gambits", "weapons", on_delete: :nullify
  add_foreign_key "monster_features", "monsters"
  add_foreign_key "player_character_maneuvers", "class_features", column: "maneuver_id"
  add_foreign_key "player_character_maneuvers", "player_characters"
  add_foreign_key "player_character_spells", "player_characters"
  add_foreign_key "player_character_spells", "spells"
  add_foreign_key "player_characters", "class_features", column: "fighting_style_id"
  add_foreign_key "player_characters", "class_features", column: "martial_archetype_id"
  add_foreign_key "player_characters", "player_classes"
  add_foreign_key "simulation_runs", "simulation_batches", on_delete: :cascade
  add_foreign_key "spell_slot_progressions", "class_features"
  add_foreign_key "weapons", "combatants"
end
