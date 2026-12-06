require "test_helper"
require "minitest/mock"

# A Monster in a fight (the seeded Goblin): .okf/models/monster.md (In combat)
class Combat::MonsterCombatTest < ActiveSupport::TestCase
  ATTACK = Combat::ActionOption.new(type: :attack)

  setup do
    SeedData.load_monster(SeedData::ROOT.join("monsters/goblin.yml"))
    @goblin = Monster.find_by!(name: "Goblin")
  end

  test "Campeão vs Goblin runs to the end, and the same seed repeats it" do
    SeedData.load_all
    fight = -> { Combat::Simulator.new(party_one: [ PlayerCharacter.find_by!(name: "Campeão") ], party_two: [ Monster.find_by!(name: "Goblin") ], seed: 3).call }

    result = fight.call

    assert_equal :victory, result[:outcome]
    assert_includes result[:round_log].flat_map { |round| round[:turns] }.pluck(:actor_name), "Goblin"
    assert_equal result, fight.call
  end

  test "its turn options are its weapons, in the stat block's order whatever the rows'" do
    scimitar = @goblin.monster_features.find_by!(slug: "scimitar")
    scimitar.update_columns(slug: "zz-scimitar") # now last in the table and in the slug index
    assert_equal scimitar.id, MonsterFeature.connection.select_value("SELECT id FROM monster_features ORDER BY ctid DESC LIMIT 1")

    options = Combat::Participant.new(@goblin.reload).action_options

    assert_equal [ [ :attack, "Cimitarra" ], [ :attack, "Arco Curto" ] ], options.map { |option| [ option.type, option.weapon.name ] }
  end

  test "at random it uses either weapon, against a living enemy" do
    enemies = [ player_characters(:aragorn), player_characters(:merlin) ]
    attacks = (1..20).map do |seed|
      encounter = build_encounter(party_one: [ @goblin ], party_two: enemies, hit_points: { enemies.first.combatant.id => 0 })
      turn = build_turn_executor(encounter, rng: Random.new(seed)).take_turn(participant_of(encounter, @goblin), round: 1, turn: 1).sole
      assert_equal [ { type: :attack }, "aleatório" ], [ turn.action, turn.gambit ]
      turn.results.sole
    end

    assert_equal %w[ scimitar shortbow ], attacks.pluck(:weapon_slug).uniq.sort
    assert_equal [ "Merlin" ], attacks.pluck(:target_name).uniq
  end

  # Other ability scores, and a Combatant's basic attack: none of them may reach the stat block's final values.
  test "it rolls d20 + 4 to hit and deals 1d6 + 2, or 2d6 + 2 on a natural 20 only, whatever its ability scores" do
    @goblin.combatant.update!(strength: 20, dexterity: 18, proficiency_bonus: 6, attack_bonus: 9, damage_dice: "1d12")

    %w[ scimitar shortbow ].each do |slug|
      { 12 => "1d6", 19 => "1d6", 20 => "2d6" }.each do |natural, dice|
        attack = goblin_attack(slug, natural:)

        assert_equal({ natural:, total: natural + 4, armor_class: 15, hit: true, crit: natural == 20 }, attack[:attack_roll])
        assert_equal [ dice ], attack.dig(:roll_outcome, :dice)
        assert_equal attack.dig(:roll_outcome, :rolls).sum + 2, attack[:amount]
        assert_equal attack[:amount], attack[:hp_before] - attack[:hp_after]
      end
    end
    miss = goblin_attack("scimitar", natural: 10) # 14 against AC 15
    assert_equal [ false, 0 ], [ miss.dig(:attack_roll, :hit), miss[:amount] ]
  end

  test "its damage has the weapon's type: a resistance to slashing halves the scimitar's, not the shortbow's" do
    player_characters(:aragorn).combatant.update!(defenses: { "slashing" => "R" })
    scimitar, shortbow = goblin_attack("scimitar", natural: 15), goblin_attack("shortbow", natural: 15)

    assert_equal scimitar[:amount] / 2, scimitar[:hp_before] - scimitar[:hp_after]
    assert_equal shortbow[:amount], shortbow[:hp_before] - shortbow[:hp_after]
  end

  test "each of its attacks logs the weapon after the target" do
    attack = goblin_attack("shortbow", natural: 15)

    assert_equal %i[ kind target_id target_name weapon_slug weapon_name advantage riders amount hp_before hp_after roll_outcome attack_roll ], attack.keys
    assert_equal [ "shortbow", "Arco Curto" ], attack.values_at(:weapon_slug, :weapon_name)
  end

  test "its features are loaded once, not per turn or attack" do
    encounter, executor = fight(@goblin, player_characters(:aragorn))
    goblin = participant_of(encounter, @goblin)
    turn = -> { executor.take_turn(goblin, round: 1, turn: 1) }
    turn.call

    assert_equal 0, CombatRegression.count_queries { 5.times { turn.call } }
  end

  test "Eldritch Strike marks it, and its save against the knight's Fireball has disadvantage" do
    knight = player_characters(:eldritch_knight_ten)
    encounter, executor = fight(knight, @goblin)
    actor, goblin = participant_of(encounter, knight), participant_of(encounter, @goblin)
    actor.available_spell_slots[3] = 1
    fireball = spells(:fireball)
    fireball.update!(effect_payload: fireball.effect_payload.merge("save" => { "ability" => "dexterity", "dc" => 15, "on_success" => "half" }))
    option = Combat::ActionOption.new(type: :cast_spell, spell: fireball, payload: fireball.effect_payload)

    attack = Dice.stub(:hit?, true) { executor.run(actor:, option: ATTACK, round: 1, turn: 1) }.results.first
    assert_equal [ [ "disadvantage_on_next_save" ], goblin.id ], [ attack[:riders].sole[:statuses], attack[:target_id] ]
    assert_not attack.key?(:weapon_slug)

    failed = with_d20(18, 12) { executor.run(actor:, option:, round: 1, turn: 1) }.results.sole # DEX +2: 20 passes DC 15, 14 does not
    assert_equal failed.dig(:roll_outcome, :total), failed[:amount]

    actor.available_spell_slots[3] = 1
    saved = with_d20(13) { executor.run(actor:, option:, round: 1, turn: 1) }.results.sole # the mark is gone; 15 passes
    assert_equal saved.dig(:roll_outcome, :total) / 2, saved[:amount]
  end

  test "a maneuver's die lands on it" do
    battle_master = player_characters(:battle_master_seven)
    encounter, executor = fight(battle_master, @goblin)
    actor = participant_of(encounter, battle_master)
    maneuver = actor.action_options.find { |option| option.class_feature&.slug == "battle-master-maneuver-precision-attack" }

    attack = Dice.stub(:hit?, true) { executor.run(actor:, option: maneuver, round: 1, turn: 1) }.results.first

    rider = attack[:riders].sole
    assert_equal [ :damage, attack[:hp_after], rider[:hp_before] - rider[:amount] ], rider.values_at(:kind, :hp_before, :hp_after)
  end

  # .okf/architecture/combat-simulator.md (Participant, copies)
  test "copies of a sheet are numbered in name and id, everywhere in the result; a sheet that fights once is not" do
    thorin, id = player_characters(:thorin), @goblin.combatant.id
    result = Combat::Simulator.new(party_one: [ thorin ], party_two: [ @goblin ] * 3, seed: 1).call
    turns = result[:round_log].flat_map { |round| round[:turns] }
    actors = turns.map { |turn| turn.values_at(:actor_id, :actor_name) }
    targets = turns.flat_map { |turn| turn[:results] }.filter_map { |entry| entry.values_at(:target_id, :target_name) if entry[:target_id] }

    copies = (1..3).map { |number| [ "#{id}-#{number}", "Goblin #{number}" ] }
    assert_equal [ thorin.combatant.id, *copies.map(&:first) ].to_set, result[:initiative].pluck(:actor_id).to_set
    assert_equal [ [ thorin.combatant.id, "Thorin" ], *copies ].to_set, (actors + targets).to_set

    alone = Combat::Simulator.new(party_one: [ thorin ], party_two: [ @goblin ], seed: 1)
    alone.call
    assert_equal [ id, "Goblin" ], alone.encounter.party_two.sole.then { |goblin| [ goblin.id, goblin.name ] }
  end

  test "each copy has its own HP, uses and statuses: the first falls and the second fights on" do
    simulation = Combat::Simulator.new(party_one: [ player_characters(:aragorn) ], party_two: [ @goblin ] * 2, seed: 4, max_rounds: 3, hit_points: { @goblin.combatant.id => 5 })
    result = simulation.call do |encounter|
      first, second = encounter.party_two
      assert_equal [ 5, 5 ], [ first, second ].map(&:current_hit_points), "hit_points: by combatant id, for every copy"
      first.take_damage(amount: 2, damage_type: "fire")
      first.add_status(Combat::Status.new(kind: "next_attack_advantage", source: second, ends: nil))
      assert_equal [ [ 3, 1 ], [ 5, 0 ] ], [ first, second ].map { |goblin| [ goblin.current_hit_points, goblin.statuses.size ] }

      first.take_damage(amount: 3, damage_type: "fire")
      assert first.dead?
      assert_not second.dead?
      assert_not encounter.over?
    end

    actors = result[:round_log].flat_map { |round| round[:turns] }.pluck(:actor_name)
    assert_includes actors, "Goblin 2"
    assert_not_includes actors, "Goblin 1"

    fighters = Combat::Simulator.new(party_one: [ player_characters(:aragorn) ] * 2, party_two: [ @goblin ], seed: 1, max_rounds: 1)
    second_wind = class_features(:fighter_second_wind).id
    fighters.call do |encounter|
      encounter.party_one.first.spend_use!(second_wind)
      assert_equal [ 0, 1 ], encounter.party_one.map { |copy| copy.uses_left(second_wind) }
    end
  end

  test "every copy follows the gambits of its combatant id, whether the sheet's or the gambits: copy" do
    aragorn = player_characters(:aragorn)
    aragorn.gambits.create!(position: 1, target: :enemy, condition: :any, action_kind: :attack)
    copied = { aragorn.combatant.id.to_s => aragorn.gambits.map(&:snapshot) }

    [ nil, copied ].each do |gambits|
      result = Combat::Simulator.new(party_one: [ aragorn ] * 2, party_two: [ @goblin ], seed: 1, max_rounds: 1, gambits:, hit_points: { @goblin.combatant.id => 100 }).call
      turns = result[:round_log].first[:turns].select { |turn| turn[:actor_party] == :party_one }

      assert_equal [ "Aragorn 1", "Aragorn 2" ], turns.pluck(:actor_name).sort
      assert_equal [ { position: 1, rule: "Inimigo: qualquer → Ataque" } ], turns.pluck(:gambit).uniq
    end
  end

  private

    # Enough HP on both sides that nobody falls.
    def fight(one, other)
      encounter = build_encounter(party_one: [ one ], party_two: [ other ], hit_points: [ one, other ].to_h { [ it.combatant.id, 1000 ] })
      [ encounter, build_turn_executor(encounter) ]
    end

    # One attack of the goblin's on an AC 15 target, as logged.
    def goblin_attack(slug, natural:)
      target = player_characters(:aragorn)
      target.combatant.update!(armor_class: 15)
      encounter, executor = fight(@goblin, target)
      actor = participant_of(encounter, @goblin)
      option = actor.action_options.find { |candidate| candidate.weapon.slug == slug }
      with_d20(natural) { executor.run(actor:, option:, round: 1, turn: 1) }.results.sole
    end

    # Each Dice.d20 call takes the next natural.
    def with_d20(*naturals, &)
      Dice.stub(:d20, ->(modifier: 0) { natural = naturals.shift; Dice::D20Roll.new(natural:, total: natural + modifier, modifier:) }, &)
    end
end
