require "test_helper"

class SimulationBatchTest < ActiveSupport::TestCase
  def batch(**attributes)
    SimulationBatch.new(party_one_ids: [ player_characters(:aragorn).combatant.id ], party_two_ids: [ player_characters(:merlin).combatant.id ], requested_count: 10, **attributes)
  end

  test "is valid with one character on each side" do
    assert batch.valid?
  end

  test "requires combatants on both sides" do
    assert_not batch(party_two_ids: []).valid?
    assert_not batch(party_one_ids: []).valid?
  end

  test "rejects a character on both sides" do
    shared = player_characters(:aragorn).combatant.id
    record = batch(party_one_ids: [ shared ], party_two_ids: [ shared, player_characters(:merlin).combatant.id ])

    assert_not record.valid?
    assert_includes record.errors[:base], "Um combatente não pode estar nos dois lados"
  end

  test "rejects unknown characters" do
    assert_not batch(party_two_ids: [ -1 ]).valid?
  end

  test "takes combatant ids: a sheet id, or a combatant without its sheet, is unknown" do
    merlin = player_characters(:merlin)
    other = Combatant.insert(merlin.combatant.attributes.except("id", "created_at", "updated_at").merge("combatable_type" => "Monster"), returning: :id).rows.sole.sole

    assert_not Combatant.exists?(merlin.id), "the sheet id must not happen to be a combatant id"
    [ merlin.id, other, -1 ].each do |id|
      record = batch(party_two_ids: [ id ])
      assert_not record.valid?
      assert_includes record.errors[:base], "Combatente inexistente selecionado"
    end
    assert_equal [ merlin.name ], batch.party_two.map(&:name)
  end

  test "allows several characters per side" do
    assert batch(party_one_ids: [ player_characters(:aragorn).combatant.id, player_characters(:elora).combatant.id ]).valid?
  end

  test "caps the batch at 1000 simulations" do
    assert batch(requested_count: 1000).valid?
    assert_not batch(requested_count: 1001).valid?
    assert_not batch(requested_count: 0).valid?
  end

  test "a seed forces exactly one simulation" do
    record = batch(requested_count: 500, seed: 42)

    assert record.valid?
    assert_equal 1, record.requested_count
  end

  test "loads fresh character instances on every call, since the simulator mutates them" do
    record = batch

    assert_not_same record.party_one.first, record.party_one.first
    assert_not_same record.party_two.first, record.party_two.first
  end

  test "sees a cancellation made through another instance" do
    record = batch(status: "running")
    record.save!
    SimulationBatch.find(record.id).cancel!

    assert record.running?, "the in-memory copy is stale"
    assert record.cancelled_in_database?
  end

  test "sees a cancellation from another process even under a job's query cache" do
    record = batch(status: "running")
    record.save!

    # Jobs run with the query cache on, and the web process's UPDATE doesn't clear this connection's cache.
    ActiveRecord::Base.cache do
      assert_not record.cancelled_in_database?
      ActiveRecord::Base.connection.raw_connection.exec("UPDATE simulation_batches SET status = 'cancelled' WHERE id = #{record.id}")
      assert record.cancelled_in_database?
    end
  end

  test "snapshots each character's sheet as its experiment settings" do
    record = batch
    record.validate

    aragorn, second_wind = player_characters(:aragorn), class_features(:fighter_second_wind).id.to_s
    assert_equal({ "name" => "Aragorn", "current_hit_points" => aragorn.max_hit_points, "armor_class" => 16, "attack_bonus" => aragorn.combatant.attack_bonus,
                   "damage_dice" => aragorn.combatant.damage_dice, "damage_type" => aragorn.combatant.damage_type, "defenses" => {},
                   "resources" => { "uses" => { second_wind => 1 }, "spell_slots" => {} },
                   "resource_limits" => { "uses" => { second_wind => { "name" => "Second Wind", "max" => 1 } }, "spell_slots" => {} } },
                 record.combatant_settings[aragorn.combatant.id.to_s])
    assert_equal [ aragorn.combatant.id, player_characters(:merlin).combatant.id ].map(&:to_s).sort, record.combatant_settings.keys.sort
  end

  test "reads sides and settings from the experiment form" do
    aragorn, merlin = player_characters(:aragorn), player_characters(:merlin)
    record = SimulationBatch.new(requested_count: 3, combatants: {
      aragorn.combatant.id.to_s => form_entry("party_one", current_hit_points: "5", armor_class: "18", defenses: { "fire" => "R", "cold" => "" }),
      merlin.combatant.id.to_s => form_entry("party_two")
    })

    assert record.valid?, record.errors.full_messages.to_sentence
    assert_equal [ aragorn.combatant.id ], record.party_one_ids
    assert_equal [ merlin.combatant.id ], record.party_two_ids
    second_wind = class_features(:fighter_second_wind).id.to_s
    assert_equal({ "name" => "Aragorn", "current_hit_points" => 5, "armor_class" => 18, "attack_bonus" => 4, "damage_dice" => "1d8", "damage_type" => "slashing",
                   "defenses" => { "fire" => "R" }, "resources" => { "uses" => { second_wind => 1 }, "spell_slots" => {} },
                   "resource_limits" => { "uses" => { second_wind => { "name" => "Second Wind", "max" => 1 } }, "spell_slots" => {} } },
                 record.combatant_settings[aragorn.combatant.id.to_s])
  end

  test "starts each limited resource full unless the form says otherwise, and freezes its name and maximum" do
    battle_master, knight = player_characters(:battle_master_seven), player_characters(:eldritch_knight_seven)
    superiority, second_wind = class_features(:fighter_battle_master_combat_superiority), class_features(:fighter_second_wind)
    record = SimulationBatch.create!(requested_count: 1, combatants: {
      battle_master.combatant.id.to_s => form_entry("party_one", resources: { "uses" => { superiority.id.to_s => "0" } }),
      knight.combatant.id.to_s => form_entry("party_two")
    })

    fighter, caster = record.combatant_settings.values_at(battle_master.combatant.id.to_s, knight.combatant.id.to_s)
    assert_equal 0, fighter.dig("resources", "uses", superiority.id.to_s)
    assert_equal 1, fighter.dig("resources", "uses", second_wind.id.to_s), "left out: the sheet's maximum"
    assert_equal({ "name" => "Superiority Dice", "max" => 4 }, fighter.dig("resource_limits", "uses", superiority.id.to_s))
    assert_equal({ "1" => 2 }, caster.dig("resources", "spell_slots"), "only levels with slots")
    assert_equal({ "1" => 2 }, caster.dig("resource_limits", "spell_slots"))
    assert_equal({ battle_master.combatant.id => fighter["resources"], knight.combatant.id => caster["resources"] }, record.resources)
  end

  test "drops resources the sheet does not have and refuses a start outside 0 to the maximum" do
    battle_master = player_characters(:battle_master_seven)
    superiority = class_features(:fighter_battle_master_combat_superiority)
    entry = ->(start) { form_entry("party_one", resources: { "uses" => { superiority.id.to_s => start, "-7" => "3" }, "spell_slots" => { "1" => "2" }, "bogus" => {} }) }
    build = ->(start) { SimulationBatch.new(requested_count: 1, combatants: { battle_master.combatant.id.to_s => entry.(start), player_characters(:merlin).combatant.id.to_s => form_entry("party_two") }) }

    record = build.("4")
    assert record.valid?, record.errors.full_messages.to_sentence
    assert_equal({ "uses" => { superiority.id.to_s => 4, class_features(:fighter_second_wind).id.to_s => 1, class_features(:fighter_action_surge).id.to_s => 1 }, "spell_slots" => {} },
                 record.combatant_settings.dig(battle_master.combatant.id.to_s, "resources"))
    [ "x", { "uses" => "x", "spell_slots" => [ "1" ] } ].each do |resources|
      record = SimulationBatch.new(requested_count: 1, combatants: { battle_master.combatant.id.to_s => form_entry("party_one", resources:),
                                                                    player_characters(:merlin).combatant.id.to_s => form_entry("party_two") })
      assert record.valid?, "#{resources.inspect}: dropped, so every resource starts full"
      assert_equal 4, record.combatant_settings.dig(battle_master.combatant.id.to_s, "resources", "uses", superiority.id.to_s)
    end
    [ "5", "-1", "x" ].each do |start|
      record = build.(start)
      assert_not record.valid?
      assert_includes record.errors[:base], "Battle Master Seven: Superiority Dice deve estar entre 0 e 4"
    end
  end

  test "an experiment saved before starting resources existed stays valid and starts full" do
    record = batch.tap(&:save!)
    record.update_column(:combatant_settings, record.combatant_settings.transform_values { |settings| settings.except("resources", "resource_limits") })

    assert record.reload.valid?
    assert_equal({}, record.resources)
  end

  test "rejects experiment settings the simulator cannot run" do
    aragorn = player_characters(:aragorn)
    record = SimulationBatch.new(requested_count: 3, combatants: {
      aragorn.combatant.id.to_s => form_entry("party_one", current_hit_points: (aragorn.max_hit_points + 1).to_s, armor_class: "-1", attack_bonus: "x",
                                    damage_dice: "d8", damage_type: "sonic", defenses: { "fire" => "X" }),
      player_characters(:merlin).combatant.id.to_s => form_entry("party_two")
    })

    assert_not record.valid?
    assert_equal [ "Aragorn: HP inicial deve estar entre 1 e #{aragorn.max_hit_points}", "Aragorn: CA deve ser um número inteiro a partir de 0",
                   "Aragorn: bônus de ataque deve ser um número inteiro", "Aragorn: dano deve ter o formato 1d8",
                   "Aragorn: tipo de dano inválido", "Aragorn: defesas inválidas" ], record.errors[:base]
  end

  test "applies the settings to in-memory combatants and leaves the sheet untouched" do
    aragorn = player_characters(:aragorn)
    record = SimulationBatch.create!(requested_count: 1, combatants: {
      aragorn.combatant.id.to_s => form_entry("party_one", current_hit_points: "3", armor_class: "20", attack_bonus: "9", damage_dice: "2d6",
                                    damage_type: "fire", defenses: { "cold" => "I", "fire" => "V" }),
      player_characters(:merlin).combatant.id.to_s => form_entry("party_two")
    })

    fighter = record.party_one.sole
    assert_equal 3, record.hit_points[aragorn.combatant.id], "the starting HP goes to the simulator, not the sheet"
    assert_equal 20, fighter.armor_class
    assert_equal 9, fighter.attack_bonus
    assert_equal "2d6", fighter.damage_dice
    assert_equal "fire", fighter.damage_type
    assert_equal({ "cold" => "I", "fire" => "V" }, fighter.defenses.to_h)

    assert_raises(ActiveRecord::ReadOnlyRecord) { fighter.save! }
    assert_raises(ActiveRecord::ReadOnlyRecord) { fighter.combatant.save! }

    aragorn.reload
    assert_equal 16, aragorn.armor_class
    assert_not aragorn.defenses.immune_to?(:cold)
  end

  test "a rerun copies the combatants, their settings, count and seed into a new experiment" do
    record = batch(seed: 7)
    record.save!

    copy = record.rerun
    assert copy.new_record?
    assert_equal [ record.party_one_ids, record.party_two_ids, record.combatant_settings.transform_values { |settings| settings.except("name", "resource_limits") }, 1, 7 ],
                 [ copy.party_one_ids, copy.party_two_ids, copy.combatant_settings, copy.requested_count, copy.seed ]
  end

  test "copies every character's gambits, enabled or not and in priority order, when the batch is created" do
    aragorn = player_characters(:aragorn)
    aragorn.gambits.create!(position: 2, target: :enemy, criterion: :hp_below, criterion_value: 50, action_kind: :attack, enabled: false)
    aragorn.gambits.create!(position: 1, target: :self, criterion: :any, action_kind: :class_feature, class_feature: class_features(:fighter_second_wind))

    record = batch
    record.save!

    assert_equal [ aragorn.combatant.id, player_characters(:merlin).combatant.id ].map(&:to_s).sort, record.gambit_settings.keys.sort
    assert_equal [], record.gambit_settings[player_characters(:merlin).combatant.id.to_s]
    assert_equal [
      { "position" => 1, "enabled" => true, "target" => "self", "criterion" => "any", "criterion_value" => nil, "action_kind" => "class_feature",
        "class_feature_id" => class_features(:fighter_second_wind).id, "spell_id" => nil, "monster_feature_id" => nil,
        "target_label" => "Self", "criterion_label" => "qualquer", "action_label" => "Second Wind", "label" => "Self: qualquer → Second Wind" },
      { "position" => 2, "enabled" => false, "target" => "enemy", "criterion" => "hp_below", "criterion_value" => 50, "action_kind" => "attack",
        "class_feature_id" => nil, "spell_id" => nil, "monster_feature_id" => nil,
        "target_label" => "Inimigo", "criterion_label" => "HP < 50%", "action_label" => "Ataque", "label" => "Inimigo: HP < 50% → Ataque" }
    ], SimulationBatch.find(record.id).gambit_settings[aragorn.combatant.id.to_s]
  end

  test "a monster's rules are copied too, and every one of its copies follows them, whatever the rules become" do
    SeedData.load_monster(SeedData::ROOT.join("monsters/sahuagin.yml"))
    sahuagin, aragorn = Monster.find_by!(name: "Sahuagin"), player_characters(:aragorn)
    record = SimulationBatch.create!(requested_count: 1, party_one_ids: [ aragorn.combatant.id ], party_two_ids: [ sahuagin.combatant.id ],
                                     combatant_settings: { sahuagin.combatant.id.to_s => SimulationBatch.blueprint_settings(sahuagin).merge("quantity" => 3) })
    sahuagin.gambits.destroy_all

    turns = Combat::Simulator.new(party_one: record.party_one, party_two: record.party_two, seed: 1, gambits: record.gambit_settings).call[:round_log]
      .flat_map { |round| round[:turns] }.select { |turn| turn[:actor_party] == :party_two }

    assert_operator turns.pluck(:actor_name).uniq.size, :>, 1
    assert_empty turns.map { |turn| turn[:gambit][:rule] } - [ "Inimigo: HP < 100% → Mordida + Lança", "Inimigo: qualquer → Mordida + Lança" ]
    assert_empty turns.map { |turn| turn[:results].pluck(:weapon_slug) } - [ %w[ bite spear ], %w[ bite ] ]
  end

  test "the gambits copy is never rewritten by later saves, even after the character's rules change" do
    aragorn = player_characters(:aragorn)
    rule = aragorn.gambits.create!(position: 1, target: :enemy, criterion: :any, action_kind: :attack)
    record = batch
    record.save!
    copied = record.gambit_settings

    rule.update!(criterion: :lowest_hp)
    aragorn.gambits.create!(position: 2, target: :self, criterion: :any, action_kind: :class_feature, class_feature: class_features(:fighter_second_wind))
    merlin = player_characters(:merlin) # no rules at creation: its empty copy must stay empty too
    merlin.gambits.create!(position: 1, target: :enemy, criterion: :any, action_kind: :attack)
    SimulationBatch.find(record.id).update!(status: "running")
    SimulationBatch.find(record.id).cancel!

    assert_equal copied, SimulationBatch.find(record.id).gambit_settings
    assert_equal [ "Inimigo: qualquer → Ataque" ], copied[aragorn.combatant.id.to_s].pluck("label")
    assert_equal [], SimulationBatch.find(record.id).gambit_settings[merlin.combatant.id.to_s]
  end

  test "a rerun does not copy the gambits: the new experiment takes the character's current rules" do
    aragorn = player_characters(:aragorn)
    rule = aragorn.gambits.create!(position: 1, target: :enemy, criterion: :any, action_kind: :attack)
    record = batch
    record.save!
    rule.update!(enabled: false)

    copy = record.rerun
    assert_equal({}, copy.gambit_settings)

    copy.save!
    assert_equal [ false ], copy.gambit_settings[aragorn.combatant.id.to_s].pluck("enabled")
    assert_equal [ true ], record.reload.gambit_settings[aragorn.combatant.id.to_s].pluck("enabled")
  end

  test "the log is one JSON: a header with the batch and each side's combatants, then every simulation in order" do
    aragorn, merlin = player_characters(:aragorn), player_characters(:merlin)
    aragorn.gambits.create!(position: 1, target: :enemy, criterion: :any, action_kind: :attack)
    record = batch(requested_count: 2)
    record.save!
    2.times { SimulationRunJob.perform_now(record) }

    log = JSON.parse(record.reload.logs_json)
    assert_equal JSON.pretty_generate(log), record.logs_json, "formatted for reading"

    assert_equal %w[ header simulations ], log.keys
    assert_equal %w[ batch parties ], log["header"].keys
    assert_equal %w[ id status requested_count seed summary ], log.dig("header", "batch").keys
    assert_equal [ record.id, "completed", 2, nil, 2 ], log.dig("header", "batch").values_at("id", "status", "requested_count", "seed").push(log.dig("header", "batch", "summary", "total"))
    assert_equal %w[ party_one party_two ], log.dig("header", "parties").keys
    aragorn_entry = log.dig("header", "parties", "party_one").sole
    assert_equal %w[ id name settings gambits ], aragorn_entry.keys
    assert_equal [ aragorn.combatant.id, "Aragorn", record.combatant_settings[aragorn.combatant.id.to_s].except("name") ], aragorn_entry.values_at("id", "name", "settings")
    assert_equal({ "mode" => "gambits", "rules" => [
      { "position" => 1, "enabled" => true, "target" => "Inimigo", "criterion" => "qualquer", "action" => "Ataque", "rule" => "Inimigo: qualquer → Ataque" }
    ] }, aragorn_entry["gambits"])
    assert_equal [ merlin.combatant.id, merlin.name, { "mode" => "aleatório", "rules" => [] } ],
                 log.dig("header", "parties", "party_two").sole.values_at("id", "name", "gambits")

    simulations = log["simulations"]
    assert_equal [ 1, 2 ], simulations.pluck("simulation")
    assert_equal record.simulation_runs.map(&:seed), simulations.pluck("seed")
    simulations.each do |simulation|
      assert_equal %w[ simulation seed elapsed_ms outcome winning_party total_rounds draw initiative round_log ], simulation.keys
    end
  end

  test "the log header keeps each resource's start, and its name and maximum as they were when the experiment was created" do
    battle_master = player_characters(:battle_master_seven)
    superiority = class_features(:fighter_battle_master_combat_superiority)
    record = SimulationBatch.create!(requested_count: 1, combatants: {
      battle_master.combatant.id.to_s => form_entry("party_one", resources: { "uses" => { superiority.id.to_s => "1" } }),
      player_characters(:merlin).combatant.id.to_s => form_entry("party_two")
    })
    superiority.update!(resource_name: "Renamed Dice")
    class_feature_unlocks(:battle_master_combat_superiority_level_3).update!(uses: 9)

    settings = JSON.parse(record.reload.logs_json).dig("header", "parties", "party_one").sole["settings"]
    assert_equal 1, settings.dig("resources", "uses", superiority.id.to_s)
    assert_equal({ "name" => "Superiority Dice", "max" => 4 }, settings.dig("resource_limits", "uses", superiority.id.to_s))
  end

  # The golden files hold the simulator's results in the order it builds them, every kind of entry included.
  test "the log rebuilds every turn in the simulator's order after jsonb, unknown keys last" do
    results = CombatRegression::COMPOSITIONS.keys.flat_map { |name| YAML.load_file(CombatRegression.golden_path(name), permitted_classes: [ Symbol ]).values }
    assert_operator results.size, :>=, 60
    legacy = results.first[:round_log].first[:turns].first # a key from an older run: one letter, so jsonb puts it first
    legacy[:a] = 1
    legacy[:action] = legacy[:action].merge(a: 1)
    record = batch(requested_count: results.size)
    record.save!
    results.each { |result| record.simulation_runs.create!(seed: 1, elapsed_ms: 1, outcome: result[:outcome], result:) }

    stored = record.simulation_runs.map(&:result)
    simulations = JSON.parse(record.logs_json)["simulations"]

    expected = JSON.parse(results.to_json)
    assert_not_equal expected.pluck("round_log").to_json, stored.pluck("round_log").to_json, "jsonb must have shuffled the keys"
    assert_equal expected.pluck("round_log").to_json, simulations.pluck("round_log").to_json
    assert_equal expected.pluck("initiative").to_json, simulations.pluck("initiative").to_json
    assert_equal "a", stored.first.dig("round_log", 0, "turns", 0).keys.first
    turn = simulations.first.dig("round_log", 0, "turns", 0)
    assert_equal [ "a", "a" ], [ turn.keys.last, turn["action"].keys.last ]
  end

  test "the log keeps each combatant's name from the batch's creation; a rerun takes the current one" do
    aragorn = player_characters(:aragorn)
    record = batch
    record.save!
    aragorn.update!(name: "Aragorn Renomeado")
    record.cancel!

    assert_equal "Aragorn", JSON.parse(SimulationBatch.find(record.id).logs_json).dig("header", "parties", "party_one", 0, "name")

    copy = record.rerun
    copy.save!
    assert_equal "Aragorn Renomeado", JSON.parse(copy.logs_json).dig("header", "parties", "party_one", 0, "name")
  end

  test "a batch from before names were frozen never gets today's name on a later save" do
    record = batch
    record.save!
    record.update_columns(combatant_settings: record.combatant_settings.transform_values { |settings| settings.except("name") })
    SimulationBatch.find(record.id).cancel!

    assert_nil JSON.parse(SimulationBatch.find(record.id).logs_json).dig("header", "parties", "party_one", 0, "name")
  end

  test "a monster fights in a batch, in as many copies as its quantity, with its settings and never changed" do
    record = monster_batch(quantity: "4", current_hit_points: "5", armor_class: "12", defenses: { "fire" => "R", "cold" => "" })

    assert_equal({ "name" => "Goblin", "current_hit_points" => 5, "armor_class" => 12, "defenses" => { "fire" => "R" }, "quantity" => 4,
                   "max_hit_points" => 7, "roll_hit_points" => false },
                 record.combatant_settings[goblin.combatant.id.to_s])
    assert_equal [ [ "Goblin" ] * 4, [ "Aragorn" ] ], [ record.party_two, record.party_one ].map { it.map(&:name) }
    assert_equal({ goblin.combatant.id => 5, player_characters(:aragorn).combatant.id => 8 }, record.hit_points)
    assert_equal [ [ 12, { "fire" => "R" } ] ], record.party_two.map { |sheet| [ sheet.armor_class, sheet.defenses.to_h ] }.uniq
    record.party_two.each do |sheet|
      assert_raises(ActiveRecord::ReadOnlyRecord) { sheet.save! }
      assert_raises(ActiveRecord::ReadOnlyRecord) { sheet.combatant.save! }
    end

    before = [ goblin.attributes, goblin.combatant.attributes ]
    SimulationRunJob.perform_now(record)
    assert record.reload.completed?
    assert_equal before, goblin.reload.then { |monster| [ monster.attributes, monster.combatant.attributes ] }
  end

  test "a monster's settings default to its stat block, one copy and no weapon" do
    record = batch(party_two_ids: [ goblin.combatant.id ])
    record.save!

    assert_equal({ "name" => "Goblin", "current_hit_points" => 7, "armor_class" => 15, "defenses" => {}, "quantity" => 1, "max_hit_points" => 7, "roll_hit_points" => false },
                 record.combatant_settings[goblin.combatant.id.to_s])
    assert_equal [ "Goblin" ], record.party_two.map(&:name)

    record.update_columns(combatant_settings: record.combatant_settings.transform_values { it.except("quantity", "max_hit_points", "roll_hit_points") })
    old = SimulationBatch.find(record.id)
    assert_equal 1, old.party_two.size
    assert old.valid?
    assert_equal [ {}, [] ], [ old.max_hit_points, old.roll_hit_points ], "an experiment from before them keeps the stat block's maximum, unrolled"
    assert old.rerun.tap(&:save!).combatant_settings[goblin.combatant.id.to_s].values_at("max_hit_points", "roll_hit_points") == [ 7, false ]
  end

  test "a later save never changes the settings the experiment ran with" do
    record = monster_batch(quantity: "4", current_hit_points: "5", armor_class: "12")
    saved = record.reload.combatant_settings
    saved.each { |id, settings| assert_not_equal SimulationBatch.blueprint_settings(Combatant.find(id).combatable), settings.except("name"), "must differ from the sheet" }

    SimulationBatch.find(record.id).cancel!

    assert_equal saved, record.reload.combatant_settings
  end

  test "a quantity outside 1..20, or a starting HP outside the stat block's, is refused and kept as typed" do
    { "0" => 0, "21" => 21, "-1" => -1, "" => "", "abc" => "abc", "1.5" => "1.5", nil => "" }.each do |typed, kept|
      record = monster_batch(quantity: typed)
      assert_not record.persisted?, typed.inspect
      assert_equal [ "Goblin: quantidade deve ser um número inteiro entre 1 e 20" ], record.errors[:base]
      assert_equal kept, record.settings_for(goblin)["quantity"]
    end
    [ 1, 20 ].each { assert_equal it, monster_batch(quantity: it.to_s).party_two.size }

    { "0" => 0, "8" => 8, "" => "", "abc" => "abc", "2.5" => "2.5" }.each do |typed, kept|
      record = monster_batch(current_hit_points: typed)
      assert_equal [ "Goblin: HP inicial deve estar entre 1 e 7" ], record.errors[:base], typed.inspect
      assert_equal kept, record.settings_for(goblin)["current_hit_points"]
    end
  end

  test "a quantity never multiplies a character" do
    aragorn, merlin = player_characters(:aragorn), player_characters(:merlin)
    record = SimulationBatch.create!(requested_count: 1, combatants: {
      aragorn.combatant.id => form_entry("party_one", quantity: "5"), merlin.combatant.id => form_entry("party_two", quantity: "abc")
    })

    assert_equal [ [ "Aragorn" ], [ "Merlin" ] ], [ record.party_one, record.party_two ].map { it.map(&:name) }
    assert_not record.combatant_settings.values.any? { it.key?("quantity") }

    # Not even one that got into the column some other way.
    record.update_columns(combatant_settings: record.combatant_settings.transform_values { it.merge("quantity" => 5) })
    assert_equal 1, SimulationBatch.find(record.id).party_one.size
  end

  test "a rerun keeps the quantity" do
    record = monster_batch(quantity: "4")
    copy = record.rerun
    copy.save!

    assert_equal 4, copy.party_two.size
  end

  test "a monster's maximum HP is informed between its hit dice's minimum and maximum, and its starting HP goes up to it" do
    id = goblin.combatant.id
    record = monster_batch(max_hit_points: "12", current_hit_points: "12")
    assert_equal [ 12, 12 ], record.combatant_settings[id.to_s].values_at("max_hit_points", "current_hit_points")
    assert_equal({ id => 12 }, record.max_hit_points)
    assert_equal 2, monster_batch(max_hit_points: "2", current_hit_points: "2").settings_for(goblin)["max_hit_points"]

    { "1" => 1, "13" => 13, "" => "", "abc" => "abc" }.each do |typed, kept|
      record = monster_batch(max_hit_points: typed)
      assert_equal [ "Goblin: HP máximo deve estar entre 2 e 12" ], record.errors[:base], typed.inspect
      assert_equal kept, record.settings_for(goblin)["max_hit_points"]
    end
    assert_equal [ "Goblin: HP inicial deve estar entre 1 e 5" ], monster_batch(max_hit_points: "5", current_hit_points: "7").errors[:base]
  end

  test "a rolled monster reads neither HP field: every copy rolls its own maximum in every simulation, and the log has them" do
    id = goblin.combatant.id
    record = monster_batch(quantity: "2", seed: 1, roll_hit_points: "true", max_hit_points: nil, current_hit_points: nil)

    assert record.persisted?, record.errors.full_messages.inspect
    assert_equal [ 7, 7, true ], record.combatant_settings[id.to_s].values_at("max_hit_points", "current_hit_points", "roll_hit_points"), "the stat block's, unread"
    assert_equal [ id ], record.roll_hit_points
    assert_equal [ false, false ], [ "false", "abc" ].map { monster_batch(roll_hit_points: it).settings_for(goblin)["roll_hit_points"] }

    SimulationRunJob.perform_now(record)
    log = JSON.parse(record.reload.logs_json)
    assert_equal true, log.dig("header", "parties", "party_two").sole.dig("settings", "roll_hit_points")
    rolls = log["simulations"].sole["rolled_hit_points"]
    assert_equal [ "#{id}-1", "#{id}-2" ], rolls.pluck("actor_id")
    rolls.each { assert_includes 2..12, it["max_hit_points"] }
    assert_equal %w[ outcome winning_party total_rounds draw initiative rolled_hit_points round_log ], log["simulations"].sole.keys.drop(3)

    aragorn = player_characters(:aragorn)
    characters = SimulationBatch.create!(requested_count: 1, combatants: {
      aragorn.combatant.id => form_entry("party_one", roll_hit_points: "true"), player_characters(:merlin).combatant.id => form_entry("party_two")
    })
    assert_empty characters.roll_hit_points, "a character never rolls"
    assert_not characters.combatant_settings[aragorn.combatant.id.to_s].key?("roll_hit_points")
  end

  test "loading the monsters queries the same whatever their number and copies, features included" do
    queries = lambda do |monsters, quantity|
      record = monster_batch(quantity: quantity.to_s, monsters:)
      CombatRegression.count_queries { record.party_two.each(&:attack_options) }
    end

    assert_equal queries.([ goblin ], 1), queries.([ goblin, kobold ], 10)
  end

  # .okf/architecture/combat-simulator.md (Only the seed decides)
  test "only the seed decides an experiment with copies: the sides, the cards' order and the run change nothing" do
    aragorn, thorin = player_characters(:aragorn), player_characters(:thorin)
    cards = { aragorn => {}, goblin => { quantity: "3", max_hit_points: "7", current_hit_points: "6" }, thorin => {}, sahuagin => { quantity: "2", max_hit_points: "22" } }
    story = lambda do |order, swapped, seed|
      sides = { aragorn => 0, sahuagin => 0, thorin => 1, goblin => 1 }
      record = SimulationBatch.create!(seed:, combatants: order.to_h do |sheet|
        [ sheet.combatant.id, form_entry(%w[ party_one party_two ][swapped ? 1 - sides[sheet] : sides[sheet]], **cards[sheet]) ]
      end)
      SimulationRunJob.perform_now(record)
      result = record.simulation_runs.sole.result
      winner = result["winning_party"] && (result["winning_party"] == "party_one") ^ swapped
      [ winner, result["initiative"], result["round_log"].flat_map { |round| round["turns"].map { it.except("actor_party") } } ]
    end

    (1..8).each do |seed|
      expected = story.(cards.keys, false, seed)
      assert_equal 7, expected.second.pluck("actor_id").uniq.size
      assert_equal expected, story.(cards.keys, false, seed), "again, seed #{seed}"
      assert_equal expected, story.(cards.keys, true, seed), "sides swapped, seed #{seed}"
      assert_equal expected, story.(cards.keys.reverse, true, seed), "cards reversed and sides swapped, seed #{seed}"
      assert_equal expected, story.(cards.keys.rotate, false, seed), "cards reordered, seed #{seed}"
    end
  end

  test "the log has the quantity in its header, and each copy's own name and id" do
    id = goblin.combatant.id
    record = monster_batch(quantity: "2", seed: 1)
    SimulationRunJob.perform_now(record)
    log = JSON.parse(record.reload.logs_json)

    assert_equal [ id, "Goblin", 2 ], log.dig("header", "parties", "party_two").sole.then { |entry| [ entry["id"], entry["name"], entry.dig("settings", "quantity") ] }
    simulation = log["simulations"].sole
    assert_equal [ "#{id}-1", "#{id}-2", player_characters(:aragorn).combatant.id ].to_set, simulation["initiative"].pluck("actor_id").to_set
    turns = simulation["round_log"].flat_map { |round| round["turns"] }.select { |turn| turn["actor_party"] == "party_two" }
    assert_equal [ [ "#{id}-1", "Goblin 1" ], [ "#{id}-2", "Goblin 2" ] ], turns.map { |turn| turn.values_at("actor_id", "actor_name") }.uniq.sort

    alone = monster_batch(quantity: "1", seed: 1)
    SimulationRunJob.perform_now(alone)
    turns = JSON.parse(alone.reload.logs_json).dig("simulations", 0, "round_log").flat_map { |round| round["turns"] }.select { |turn| turn["actor_party"] == "party_two" }
    assert_equal [ [ id, "Goblin" ] ], turns.map { |turn| turn.values_at("actor_id", "actor_name") }.uniq
  end

  test "the log has a multiattack as one turn with each attack's own weapon" do
    record = monster_batch(monsters: [ sahuagin ], max_hit_points: "22", current_hit_points: "22", seed: 1)
    SimulationRunJob.perform_now(record)
    turn = JSON.parse(record.reload.logs_json).dig("simulations", 0, "round_log").flat_map { |round| round["turns"] }.find { |entry| entry["actor_name"] == "Sahuagin" }

    assert_equal({ "type" => "attack" }, turn["action"])
    assert_equal [ [ "bite", "Mordida" ], [ "spear", "Lança" ] ], turn["results"].map { it.values_at("weapon_slug", "weapon_name") }
    turn["results"].each { assert_equal %w[ kind target_id target_name weapon_slug weapon_name advantage riders ], it.keys.first(7) }
  end

  private

    def goblin
      @goblin ||= Monster.find_by(name: "Goblin") || SeedData.load_monster(SeedData::ROOT.join("monsters/goblin.yml")).then { Monster.find_by!(name: "Goblin") }
    end

    def sahuagin
      @sahuagin ||= Monster.find_by(name: "Sahuagin") || SeedData.load_monster(SeedData::ROOT.join("monsters/sahuagin.yml")).then { Monster.find_by!(name: "Sahuagin") }
    end

    def kobold
      @kobold ||= Monster.create!(name: "Kobold", challenge_rating: 0.125, size: "small", creature_type: "humanoid", hit_dice: "2d6", combatant_attributes: { armor_class: 12, max_hit_points: 9 }).tap do |monster|
        monster.monster_features.create!(name: "Adaga", slug: "dagger", effect_payload: { kind: "damage", attack: "weapon", attack_bonus: 4, roll: "1d4 + 2", damage_type: "piercing", target: "enemy" })
      end
    end

    # Aragorn against the monsters, each with the form's entry of a monster's card.
    def monster_batch(monsters: [ goblin ], seed: nil, **overrides)
      entry = { side: "party_two", quantity: "1", max_hit_points: "7", current_hit_points: "7", armor_class: "15", defenses: {} }.merge(overrides)
      SimulationBatch.create(requested_count: 1, seed:, combatants: {
        player_characters(:aragorn).combatant.id => form_entry("party_one"), **monsters.to_h { [ it.combatant.id, entry ] }
      })
    end

    # A form entry carrying Aragorn-like defaults, overridden per test.
    def form_entry(side, **overrides)
      { "side" => side, "current_hit_points" => "8", "armor_class" => "16", "attack_bonus" => "4", "damage_dice" => "1d8",
        "damage_type" => "slashing", "defenses" => {} }.merge(overrides.transform_keys(&:to_s))
    end
end
