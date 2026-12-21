require "test_helper"
require "minitest/mock"

# A Monster in a fight (the seeded Goblin and Sahuagin): .okf/models/monster.md (In combat)
class Combat::MonsterCombatTest < ActiveSupport::TestCase
  ATTACK = Combat::ActionOption.new(type: :attack)

  setup do
    @goblin = seed_monster("goblin")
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
    scimitar = @goblin.weapons.find_by!(slug: "scimitar")
    scimitar.update_columns(slug: "zz-scimitar") # now last in the table and in the slug index
    assert_equal scimitar.id, Weapon.connection.select_value("SELECT id FROM weapons ORDER BY ctid DESC LIMIT 1")

    options = Combat::Participant.new(@goblin.reload).action_options

    assert_equal [ [ :attack, "Cimitarra" ], [ :attack, "Arco Curto" ] ], options.map { |option| [ option.type, option.weapons.sole.name ] }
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

  # Other ability scores: none of them may reach the stat block's final values.
  test "it rolls d20 + 4 to hit and deals 1d6 + 2, or 2d6 + 2 on a natural 20 only, whatever its ability scores" do
    @goblin.combatant.update!(strength: 20, dexterity: 18, proficiency_bonus: 6)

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

  test "its scimitar closes in and engages, both ways, in the turn's log; its shortbow moves nobody" do
    target = player_characters(:aragorn)
    encounter, executor = fight(@goblin, target)
    goblin, aragorn = participant_of(encounter, @goblin), participant_of(encounter, target)
    attack = ->(slug) { executor.run(actor: goblin, option: goblin.action_options.find { it.weapons.sole.slug == slug }, round: 1, turn: 1) }

    assert_not attack.("shortbow").to_h.key?(:engaged_with), "nobody engaged, nothing logged"
    assert_nil encounter.engagement.distance(goblin, aragorn), "shooting never moves the attacker"
    assert_equal({ goblin.id => [ aragorn.id ], aragorn.id => [ goblin.id ] }, attack.("scimitar").engaged_with)
    assert_equal 5, encounter.engagement.distance(goblin, aragorn)
  end

  test "each of its attacks logs the weapon after the target" do
    attack = goblin_attack("shortbow", natural: 15)

    assert_equal %i[ kind target_id target_name weapon_slug weapon_name advantage disadvantage riders amount hp_before hp_after roll_outcome attack_roll ], attack.keys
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
    assert_equal [ "arma", "Arma" ], attack.values_at(:weapon_slug, :weapon_name)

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

  test "the sahuagin's only options are its multiattacks: the bite, then the spear or the claws" do
    options = Combat::Participant.new(sahuagin).action_options

    assert_equal [ [ :attack, "multiattack", %w[ bite spear ] ], [ :attack, "multiattack-claws", %w[ bite claws ] ] ],
                 options.map { [ it.type, it.monster_feature.slug, it.weapons.map(&:slug) ] }
  end

  test "without rules the sahuagin picks either multiattack at random" do
    picks = (1..20).map do |seed|
      encounter = build_encounter(party_one: [ sahuagin ], party_two: [ player_characters(:aragorn) ], hit_points: { player_characters(:aragorn).combatant.id => 1000 })
      turn = build_turn_executor(encounter, rng: Random.new(seed), gambits: {}).take_turn(encounter.party_one.sole, round: 1, turn: 1).sole
      [ turn.gambit, turn.results.pluck(:weapon_slug) ]
    end

    assert_equal [ [ "aleatório", %w[ bite claws ] ], [ "aleatório", %w[ bite spear ] ] ], picks.uniq.sort
  end

  test "the sahuagin's rules: a wounded enemy, else any, each attack aiming again" do
    aragorn, merlin = enemies = [ player_characters(:aragorn), player_characters(:merlin) ]
    any, wounded = { position: 2, rule: "Inimigo: qualquer → Mordida + Lança" }, { position: 1, rule: "Inimigo: HP < 100% → Mordida + Lança" }
    unhurt = enemies.to_h { [ it.combatant.id, it.max_hit_points ] }

    # The HP they start with, the two attacks' naturals (two per attack with Blood Frenzy's advantage) => the rule and both targets.
    { [ { merlin.combatant.id => merlin.max_hit_points - 1 }, [ 2 ] * 4 ] => [ wounded, %w[ Merlin Merlin ] ],
      [ { merlin.combatant.id => 1 }, [ 19 ] * 3 ] => [ wounded, %w[ Merlin Aragorn ] ] }.each do |(hit_points, naturals), expected|
      encounter = build_encounter(party_one: [ sahuagin ], party_two: enemies, hit_points: unhurt.merge(hit_points))
      turn = with_d20(*naturals) { build_turn_executor(encounter).take_turn(encounter.party_one.sole, round: 1, turn: 1) }.sole

      assert_equal [ expected, %w[ bite spear ] ], [ [ turn.gambit, turn.results.pluck(:target_name) ], turn.results.pluck(:weapon_slug) ], hit_points.inspect
    end

    turns = (1..20).map do |seed| # nobody hurt, both attacks missing
      encounter = build_encounter(party_one: [ sahuagin ], party_two: enemies, hit_points: unhurt)
      with_d20(2, 2) { build_turn_executor(encounter, rng: Random.new(seed)).take_turn(encounter.party_one.sole, round: 1, turn: 1) }.sole
    end
    assert_equal [ any ], turns.map(&:gambit).uniq
    assert_equal %w[ Aragorn Merlin ].product(%w[ Aragorn Merlin ]).to_set, turns.map { it.results.pluck(:target_name) }.to_set
  end

  test "a rule picks the multiattack it names, or the weapon it names of a monster without one" do
    claws = sahuagin.then { [ it, { action_kind: :monster_feature, monster_feature: it.monster_features.find_by!(slug: "multiattack-claws") }, %w[ bite claws ] ] }
    shortbow = [ @goblin, { action_kind: :attack, weapon: @goblin.weapons.find_by!(slug: "shortbow") }, %w[ shortbow ] ]
    [ claws, shortbow ].each do |monster, action, weapons|
      monster.replace_gambits([ { target: :enemy, criterion: :any, **action } ])
      encounter, executor = fight(monster, player_characters(:aragorn))

      assert_equal weapons, executor.take_turn(encounter.party_one.sole, round: 1, turn: 1).sole.results.pluck(:weapon_slug)
    end
  end

  test "an Ataque that names no weapon draws one of the monster's weapons on the seed" do
    @goblin.replace_gambits([ { target: :enemy, criterion: :any, action_kind: :attack } ])
    weapons = (1..20).map do |seed|
      encounter = build_encounter(party_one: [ @goblin ], party_two: [ player_characters(:aragorn) ], hit_points: { player_characters(:aragorn).combatant.id => 1000 })
      build_turn_executor(encounter, rng: Random.new(seed)).take_turn(encounter.party_one.sole, round: 1, turn: 1).sole.results.sole[:weapon_slug]
    end

    assert_equal %w[ scimitar shortbow ], weapons.uniq.sort
  end

  test "every turn of a sahuagin, in any fight, is one entry with the bite and then the spear, or the bite alone once it ends the fight" do
    SeedData.load_all
    alone = 0
    [ [ "Campeão" ], [ "Campeão", "Mestre de Batalha" ] ].product((1..15).to_a).each do |names, seed|
      fight = -> { Combat::Simulator.new(party_one: names.map { PlayerCharacter.find_by!(name: it) }, party_two: [ sahuagin ] * 3, seed:).call }
      result = fight.call
      assert_equal result, fight.call, "seed #{seed}"

      turns = result[:round_log].flat_map { |round| round[:turns].map { |turn| [ round[:round], turn ] } }
      turns.select { |_, turn| turn[:actor_party] == :party_two }.each do |round, turn|
        assert_equal [ { type: :attack }, true, 1 ], [ turn[:action], turn[:gambit][:position].in?([ 1, 2 ]), turns.count { |r, other| r == round && other[:actor_id] == turn[:actor_id] } ]
        weapons = turn[:results].pluck(:weapon_slug)
        next assert_equal(%w[ bite spear ], weapons) if weapons.size > 1

        alone += 1
        assert_equal [ %w[ bite ], turn, :party_two ], [ weapons, turns.last.last, result[:winning_party] ]
        assert_equal 0, turn[:results].sole[:hp_after]
      end
    end
    assert_operator alone, :positive?
  end

  test "at random, each attack of the multiattack picks its own living target: the spear goes to whoever the bite left standing" do
    enemies = [ player_characters(:aragorn), player_characters(:merlin) ]
    targets = lambda do |seed, hit_points|
      encounter = build_encounter(party_one: [ sahuagin ], party_two: enemies, hit_points: enemies.to_h { [ it.combatant.id, hit_points ] })
      executor = build_turn_executor(encounter, rng: Random.new(seed), gambits: {})
      with_d20(*[ 19 ] * 4) { executor.take_turn(encounter.party_one.sole, round: 1, turn: 1) }.sole.results.pluck(:target_name) # up to two each: Blood Frenzy
    end

    assert_equal %w[ Aragorn Merlin ].product(%w[ Aragorn Merlin ]).to_set, (1..20).map { targets.(it, 1000) }.to_set
    assert_equal [ %w[ Aragorn Merlin ], %w[ Merlin Aragorn ] ], (1..20).map { targets.(it, 1) }.uniq.sort
  end

  test "each attack of the multiattack rolls d20 + 3 and its own weapon's damage, a critical hit doubling that attack's dice only" do
    { [ 12, 19 ] => [ [ "1d4" ], [ "1d8" ] ], [ 20, 12 ] => [ [ "2d4" ], [ "1d8" ] ], [ 12, 20 ] => [ [ "1d4" ], [ "2d8" ] ] }.each do |naturals, dice|
      attacks = sahuagin_attacks(*naturals)

      assert_equal %w[ bite spear ], attacks.pluck(:weapon_slug)
      assert_equal naturals.map { { natural: it, total: it + 3, armor_class: 15, hit: true, crit: it == 20 } }, attacks.pluck(:attack_roll)
      assert_equal dice, attacks.map { it.dig(:roll_outcome, :dice) }
      attacks.each do |attack|
        assert_equal attack.dig(:roll_outcome, :rolls).sum + 1, attack[:amount]
        assert_equal attack[:amount], attack[:hp_before] - attack[:hp_after]
      end
    end
    assert_equal [ [ false, 0 ], [ true, true ] ], sahuagin_attacks(11, 12).then { |bite, spear| [ [ bite.dig(:attack_roll, :hit), bite[:amount] ], [ spear.dig(:attack_roll, :hit), spear[:amount].positive? ] ] }
  end

  test "each attack of the multiattack has its own weapon's damage type and reads like any monster's in the log" do
    sahuagin.weapons.find_by!(slug: "bite").update!(damage_type: "fire")
    player_characters(:aragorn).combatant.update!(defenses: { "piercing" => "I" })
    bite, spear = attacks = sahuagin_attacks(15, 15)

    assert_equal [ bite[:amount], 0 ], attacks.map { it[:hp_before] - it[:hp_after] }
    assert_equal [ [ "bite", "Mordida" ], [ "spear", "Lança" ] ], attacks.map { it.values_at(:weapon_slug, :weapon_name) }
    assert_equal [ %i[ kind target_id target_name weapon_slug weapon_name advantage disadvantage riders amount hp_before hp_after roll_outcome attack_roll ] ], attacks.map(&:keys).uniq
    assert_operator spear[:amount], :positive?
  end

  test "a multiattack's turns load its features once, and one of a weapon the monster lost fails out loud" do
    encounter, executor = fight(sahuagin, player_characters(:aragorn))
    turn = -> { executor.take_turn(encounter.party_one.sole, round: 1, turn: 1) }
    turn.call
    assert_equal 0, CombatRegression.count_queries { 5.times { turn.call } }

    Weapon.where(slug: "spear").delete_all
    error = assert_raises(KeyError) { Combat::Simulator.new(party_one: [ player_characters(:aragorn) ], party_two: [ sahuagin ], seed: 1, hit_points: { sahuagin.combatant.id => 1000 }).call }
    assert_match(/spear/, error.message)
  end

  test "a multiattack may repeat a weapon" do
    sahuagin.monster_features.find_by!(slug: "multiattack").update!(effect_payload: { kind: "multiattack", attacks: %w[ claws bite claws ] })
    encounter, executor = fight(sahuagin, player_characters(:aragorn))

    assert_equal %w[ claws bite claws ], executor.take_turn(encounter.party_one.sole, round: 1, turn: 1).sole.results.pluck(:weapon_slug)
  end

  test "Blood Frenzy: the sahuagin attacks whoever is below their maximum HP with advantage, checked at each attack" do
    # [ advantage, natural ] of the bite and of the spear: without advantage an attack takes one d20, with it the best of two.
    { [ 100, [ 2, 3 ] ] => [ [ false, 2 ], [ false, 3 ] ],          # unhurt, and both miss
      [ 100, [ 15, 3, 16 ] ] => [ [ false, 15 ], [ true, 16 ] ],    # the bite hurts them: the spear has it
      [ 99, [ 4, 17, 18, 5 ] ] => [ [ true, 17 ], [ true, 18 ] ],   # one HP missing from the start
      [ 1000, [ 2, 3 ] ] => [ [ false, 2 ], [ false, 3 ] ] }.each do |(hit_points, naturals), expected| # above the maximum
      assert_equal expected, frenzied_attacks(hit_points:, naturals:).map { [ it[:advantage], it.dig(:attack_roll, :natural) ] }, [ hit_points, naturals ].inspect
    end
  end

  test "Blood Frenzy: only against the copy that is wounded, whichever the turn's other attack aimed at" do
    @goblin.combatant.update!(max_hit_points: 100)
    seen = (1..20).map do |seed|
      encounter = build_encounter(party_one: [ sahuagin ], party_two: [ @goblin ] * 2)
      encounter.party_two.first.take_damage(amount: 1, damage_type: :slashing)
      executor = build_turn_executor(encounter, rng: Random.new(seed), gambits: {})
      turn = with_d20(*[ 2 ] * 4) { executor.take_turn(encounter.party_one.sole, round: 1, turn: 1) }.sole # every attack misses
      turn.results.map { [ it[:hp_before], it[:advantage] ] }
    end

    assert_equal [ [ 99, true ], [ 100, false ] ].repeated_permutation(2).to_set, seen.to_set
  end

  test "Blood Frenzy: healed back to the maximum, the target no longer gives advantage" do
    attacks = frenzied_attacks(hit_points: 90, naturals: [ 2, 3 ]) { it.heal(10) }

    assert_equal [ false, false ], attacks.pluck(:advantage)
  end

  test "Blood Frenzy on a target with a mark gives one advantage and uses up the mark" do
    target = nil
    attacks = frenzied_attacks(hit_points: 90, naturals: [ 2, 17, 3, 18 ]) do |participant|
      target = participant
      target.add_status(Combat::Status.new(kind: "next_attack_advantage", source: target, ends: nil))
    end

    assert_equal [ [ true, 17 ], [ true, 18 ] ], attacks.map { [ it[:advantage], it.dig(:attack_roll, :natural) ] }
    assert_empty target.statuses
  end

  test "Blood Frenzy is the sahuagin's: neither a goblin nor a character attacks the wounded with advantage" do
    merlin = player_characters(:merlin)
    [ @goblin, player_characters(:aragorn) ].each do |sheet|
      encounter = build_encounter(party_one: [ sheet ], party_two: [ merlin ], hit_points: { merlin.combatant.id => 1 })
      option = encounter.party_one.sole.action_options.first
      attacks = with_d20(2, 2) { build_turn_executor(encounter).run(actor: encounter.party_one.sole, option:, round: 1, turn: 1) }.results

      assert encounter.party_two.sole.wounded?
      assert_equal [ false ], attacks.pluck(:advantage).uniq, sheet.name
    end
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
    aragorn.gambits.create!(position: 1, target: :enemy, criterion: :any, action_kind: :attack)
    copied = { aragorn.combatant.id.to_s => aragorn.gambits.map(&:snapshot) }

    [ nil, copied ].each do |gambits|
      result = Combat::Simulator.new(party_one: [ aragorn ] * 2, party_two: [ @goblin ], seed: 1, max_rounds: 1, gambits:, hit_points: { @goblin.combatant.id => 100 }).call
      turns = result[:round_log].first[:turns].select { |turn| turn[:actor_party] == :party_one }

      assert_equal [ "Aragorn 1", "Aragorn 2" ], turns.pluck(:actor_name).sort
      assert_equal [ { position: 1, rule: "Inimigo: qualquer → Ataque" } ], turns.pluck(:gambit).uniq
    end
  end

  test "max_hit_points: every copy's own maximum, where it starts unless hit_points says otherwise, and where healing stops" do
    id = @goblin.combatant.id
    simulation = Combat::Simulator.new(party_one: [ player_characters(:aragorn) ], party_two: [ @goblin ] * 2, seed: 1, max_rounds: 1, max_hit_points: { id => 10 })
    simulation.call do |encounter|
      first, second = encounter.party_two
      assert_equal [ [ 10, 10 ], [ 10, 10 ] ], [ first, second ].map { [ it.max_hit_points, it.current_hit_points ] }
      first.take_damage(amount: 3, damage_type: "fire")
      assert first.wounded?
      first.heal(100)
      assert_equal 10, first.current_hit_points
    end

    wounded = Combat::Simulator.new(party_one: [ player_characters(:aragorn) ], party_two: [ @goblin ], seed: 1, max_rounds: 1, max_hit_points: { id => 10 }, hit_points: { id => 4 })
    wounded.call { |encounter| assert_equal [ 10, 4 ], encounter.party_two.sole.then { [ it.max_hit_points, it.current_hit_points ] } }
  end

  test "roll_hit_points: each copy rolls its maximum on the seed's own stream, in copy order, and starts full; the dice and choices do not move" do
    id = @goblin.combatant.id
    fight = ->(**options) do
      copies = nil
      result = Combat::Simulator.new(party_one: [ player_characters(:aragorn) ], party_two: [ @goblin ] * 3, seed: 7, max_rounds: 2, **options)
        .call { |encounter| copies = encounter.party_two.map { [ it.max_hit_points, it.current_hit_points ] } }
      [ result, copies ]
    end

    rolled, copies = fight.(roll_hit_points: [ id ], hit_points: { id => 1 })
    stream = Random.new(Digest::SHA256.hexdigest("7:hit_points").hex)
    expected = Array.new(3) { stream.rand(1..6) + stream.rand(1..6) }
    assert_equal expected.zip(expected), copies, "2d6 + 0 per copy, each starting full whatever hit_points says"
    assert_equal expected.each_with_index.map { |max, index| { actor_id: "#{id}-#{index + 1}", max_hit_points: max } }, rolled[:rolled_hit_points]
    assert_equal rolled, fight.(roll_hit_points: [ id ], hit_points: { id => 1 }).first, "the same seed rolls the same"

    fixed, = fight.()
    assert_not fixed.key?(:rolled_hit_points), "nothing rolled, nothing logged"
    assert_equal fixed[:initiative], rolled[:initiative], "the rolls draw from neither the dice nor the choices"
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
      option = actor.action_options.find { |candidate| candidate.weapons.sole.slug == slug }
      with_d20(natural) { executor.run(actor:, option:, round: 1, turn: 1) }.results.sole
    end

    # Fresh from the database.
    def sahuagin
      seed_monster("sahuagin")
    end

    # A sahuagin's turn on an AC 15 target, as logged.
    def sahuagin_attacks(*naturals)
      target = player_characters(:aragorn)
      target.combatant.update!(armor_class: 15)
      encounter, executor = fight(sahuagin, target)
      with_d20(*naturals) { executor.take_turn(encounter.party_one.sole, round: 1, turn: 1) }.sole.results
    end

    # A sahuagin's turn on an AC 15 target with 100 maximum HP, as logged; the block gets the target first.
    def frenzied_attacks(hit_points:, naturals:)
      target = player_characters(:aragorn)
      target.combatant.update!(armor_class: 15, max_hit_points: 100)
      encounter = build_encounter(party_one: [ sahuagin ], party_two: [ target ], hit_points: { target.combatant.id => hit_points })
      yield encounter.party_two.sole if block_given?
      with_d20(*naturals) { build_turn_executor(encounter).take_turn(encounter.party_one.sole, round: 1, turn: 1) }.sole.results
    end

    # Each Dice.d20 call takes the next natural.
    def with_d20(*naturals, &)
      Dice.stub(:d20, ->(modifier: 0) { natural = naturals.shift; Dice::D20Roll.new(natural:, total: natural + modifier, modifier:) }, &)
    end
end
