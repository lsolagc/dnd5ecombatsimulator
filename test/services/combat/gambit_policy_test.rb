require "test_helper"

class Combat::GambitPolicyTest < ActiveSupport::TestCase
  test "an ally rule includes the actor itself" do
    actor = player_characters(:elora)
    mend = Spell.create!(name: "Test Mend", slug: "test-mend", level: 0, school: "evocation", description: "Test-only ally heal.",
                         effect_payload: { kind: "heal", roll: "1d4", target: "ally" })
    PlayerCharacterSpell.create!(player_character: actor, spell: mend)
    ally = player_characters(:aragorn)
    enemy = player_characters(:merlin)
    actor.gambits.build(position: 1, target: :ally, criterion: :hp_below, criterion_value: 50, action_kind: :spell, spell: mend)
    # Below 50% of 10; the ally sturdy, so only the actor qualifies.
    encounter = build_encounter(party_one: [ ally, actor ], party_two: [ enemy ], hit_points: { actor.combatant.id => 4, ally.combatant.id => 1000 })
    actor = participant_of(encounter, actor)

    chosen = Combat::GambitPolicy.new(encounter:, rng: Random.new(1)).choose(actor:, options: actor.action_options)

    assert_equal :cast_spell, chosen&.type
    assert_equal actor, chosen.target
  end

  test "hp_below fires only strictly below the threshold" do
    actor = player_characters(:thorin)
    enemy = player_characters(:aragorn) # max 12
    gambit = actor.gambits.build(position: 1, target: :enemy, criterion: :hp_below, criterion_value: 50, action_kind: :attack)
    encounter = build_encounter(party_one: [ actor ], party_two: [ enemy ], hit_points: { enemy.combatant.id => 6 }) # exactly 50%
    actor, enemy = participant_of(encounter, actor), participant_of(encounter, enemy)
    policy = Combat::GambitPolicy.new(encounter:, rng: Random.new(1))

    assert_nil policy.target(actor:, gambit:)

    enemy.take_damage(amount: 1, damage_type: "force")
    assert_equal enemy, policy.target(actor:, gambit:)

    # 62/125 = 49.6%: below 50% even though it rounds to 50. The participant's maximum, not the sheet's (12).
    weak = Combat::Participant.new(enemy.character, max_hit_points: 125, hit_points: 62)
    encounter = Combat::Encounter.new(party_one: [ actor ], party_two: [ weak ])
    assert_equal weak, Combat::GambitPolicy.new(encounter:, rng: Random.new(1)).target(actor:, gambit:)
  end

  test "hp_below 100 fires on any HP missing, at any of them" do
    actor, first, second = player_characters(:thorin), player_characters(:merlin), player_characters(:aragorn)
    gambit = actor.gambits.build(position: 1, target: :enemy, criterion: :hp_below, criterion_value: 100, action_kind: :attack)
    encounter = build_encounter(party_one: [ actor ], party_two: [ first, second ])
    actor, first, second = [ actor, first, second ].map { participant_of(encounter, it) }
    policy = Combat::GambitPolicy.new(encounter:, rng: Random.new(1))

    assert_nil policy.target(actor:, gambit:)

    second.take_damage(amount: 1, damage_type: "force")
    assert_equal second, policy.target(actor:, gambit:)

    first.take_damage(amount: 1, damage_type: "force")
    assert_equal Set[first, second], Array.new(30) { policy.target(actor:, gambit:) }.to_set
  end

  test "a criterion several fit draws one of the living, the same one for the same RNG; lowest and highest HP draw nothing" do
    sheets = %i[aragorn aragorn_copy elora merlin].map { player_characters(it) }
    actor, hurt, other_hurt, dead = sheets
    hit_points = { hurt.combatant.id => 4, other_hurt.combatant.id => 4, dead.combatant.id => 0 }
    encounter = build_encounter(party_one: [ actor ], party_two: [ hurt, other_hurt, dead ], hit_points:)
    actor, hurt, other_hurt = [ actor, hurt, other_hurt ].map { participant_of(encounter, it) }
    targets = lambda do |criterion, criterion_value, rng|
      policy = Combat::GambitPolicy.new(encounter:, rng:)
      Array.new(30) { policy.target(actor:, gambit: Gambit.new(target: :enemy, criterion:, criterion_value:, action_kind: :attack)) }
    end

    { any: nil, resource_at_least: 1, hp_below: 100, hp_above: 1, unmarked: nil }.each do |criterion, value|
      drawn = targets.(criterion, value, Random.new(1))
      assert_equal Set[hurt, other_hurt], drawn.to_set, criterion
      assert_equal drawn, targets.(criterion, value, Random.new(1)), criterion
    end

    %i[lowest_hp highest_hp].each do |criterion|
      rng = Random.new(1)
      assert_equal [ hurt ], targets.(criterion, nil, rng).uniq, "#{criterion}: a tie goes to the first in initiative order"
      assert_equal Random.new(1), rng, criterion
    end
  end

  test "an Ataque naming a weapon takes that weapon's option; one naming none draws among the weapons on the RNG" do
    actor = player_characters(:thorin)
    bow = actor.weapons.create!(name: "Arco", attack_type: :ranged_weapon, range: 80, damage_dice: "1d6")
    encounter = build_encounter(party_one: [ actor ], party_two: [ player_characters(:aragorn) ])
    thorin = participant_of(encounter, actor)
    choose = lambda do |gambit, seed|
      rules = { thorin.id.to_s => [ gambit.snapshot ] } # the experiment's copy, so its weapon_id too
      Combat::GambitPolicy.new(encounter:, rng: Random.new(seed), gambits: rules).choose(actor: thorin, options: thorin.action_options)
    end
    named = Gambit.new(position: 1, target: :enemy, criterion: :any, action_kind: :attack, weapon: bow)
    any = Gambit.new(position: 1, target: :enemy, criterion: :any, action_kind: :attack)

    assert_equal [ [ bow ] ], (1..10).map { choose.(named, it).weapons }.uniq
    assert_equal [ "arco", "arma" ], (1..20).map { choose.(any, it).weapons.sole.slug }.uniq.sort
  end

  test "a copy of the rules stands in for the actor's own: enabled ones by position, logged with the copy's label" do
    actor = player_characters(:aragorn)
    actor.gambits.build(position: 1, target: :enemy, criterion: :any, action_kind: :attack) # its own rule
    second_wind = Gambit.new(position: 2, target: :self, criterion: :any, action_kind: :class_feature, class_feature: class_features(:fighter_second_wind))
    attack = Gambit.new(position: 1, target: :enemy, criterion: :any, action_kind: :attack)
    disabled = Gambit.new(position: 3, target: :enemy, criterion: :any, action_kind: :attack, enabled: false)
    copy = { actor.combatant.id.to_s => [ second_wind.snapshot.merge("label" => "rótulo da cópia"), disabled.snapshot, attack.snapshot ] }
    encounter = build_encounter(party_one: [ actor ], party_two: [ player_characters(:merlin) ])
    policy = Combat::GambitPolicy.new(encounter:, rng: Random.new(1), gambits: copy)

    rules = policy.rules_for(participant_of(encounter, actor))

    assert_equal [ 1, 2 ], rules.map(&:position)
    assert rules.none?(&:persisted?)
    assert_equal [ { position: 1, rule: attack.label }, { position: 2, rule: "rótulo da cópia" } ], rules.map { |rule| policy.log(rule) }
  end
end
