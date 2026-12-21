require "test_helper"

class Combat::EffectExecutorTest < ActiveSupport::TestCase
  setup do
    @fighter = Combat::Participant.new(player_characters(:aragorn), hit_points: 5) # max_hit_points: 12, strength: 15 (mod +2)
  end

  test "heal effect increases target HP" do
    Random.srand(1)
    effect = Combat::EffectInstance.new(kind: :heal, roll_expression: "1d4", target_type: "self")

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: @fighter)

    assert_equal :heal, result.kind
    assert result.applied
    assert_equal 5, result.hp_before
    assert result.hp_after > 5
    assert result.hp_after <= @fighter.max_hit_points
  end

  test "heal effect caps at max HP" do
    @fighter = Combat::Participant.new(@fighter.character, hit_points: 11) # 1 below max

    effect = Combat::EffectInstance.new(kind: :heal, roll_expression: "1d10", target_type: "self")

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: @fighter)

    assert_equal @fighter.max_hit_points, result.hp_after
  end

  test "heal effect includes roll_outcome breakdown" do
    Random.srand(1)
    effect = Combat::EffectInstance.new(kind: :heal, roll_expression: "1d10 + actor_level", target_type: "self")

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: @fighter)

    assert_instance_of Combat::RollOutcome, result.roll_outcome
    assert_equal "1d10 + actor_level", result.roll_outcome.expression
    assert result.roll_outcome.total >= 2 # min 1d10(1) + level(1)
  end

  test "damage effect reduces target HP" do
    Random.srand(1)
    effect = Combat::EffectInstance.new(
      kind: :damage,
      roll_expression: "1d4",
      target_type: "target",
      damage_type: "fire"
    )
    target = Combat::Participant.new(player_characters(:aragorn_copy))

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    assert_equal :damage, result.kind
    assert result.hp_after < result.hp_before
  end

  test "damage effect defaults to bludgeoning damage type" do
    target = Combat::Participant.new(player_characters(:aragorn_copy))
    hp_before = target.current_hit_points

    effect = Combat::EffectInstance.new(kind: :damage, roll_expression: "1d4", target_type: "target")

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    assert result.hp_after < hp_before
  end

  test "a crit doubles the dice of an effect riding on a weapon attack" do
    target = Combat::Participant.new(player_characters(:aragorn_copy))
    effect = Combat::EffectInstance.new(kind: :damage, roll_expression: "1d1", target_type: "enemy")

    assert_equal 1, Combat::EffectExecutor.call(effect:, actor: @fighter, target:).amount
    assert_equal 2, Combat::EffectExecutor.call(effect:, actor: @fighter, target:, crit: true).amount
  end

  test "raises for unknown effect kind" do
    effect = Combat::EffectInstance.new(kind: :unknown_kind, roll_expression: "1d4", target_type: "self")

    assert_raises(ArgumentError) do
      Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: @fighter)
    end
  end

  test "damage effect with a save applies full damage when the target fails" do
    Random.srand(1) # 1d10 roll = 6, target's dexterity save total = 13
    effect = Combat::EffectInstance.new(
      kind: :damage,
      roll_expression: "1d10",
      target_type: "target",
      save: { "ability" => "dexterity", "dc" => 20, "on_success" => "half" }
    )
    target = Combat::Participant.new(player_characters(:aragorn_copy))

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    refute result.saving_throw.success
    assert_equal 6, result.amount
  end

  test "damage effect with a save applies half damage when the target succeeds" do
    Random.srand(1) # 1d10 roll = 6, target's dexterity save total = 13
    effect = Combat::EffectInstance.new(
      kind: :damage,
      roll_expression: "1d10",
      target_type: "target",
      save: { "ability" => "dexterity", "dc" => 5, "on_success" => "half" }
    )
    target = Combat::Participant.new(player_characters(:aragorn_copy))

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    assert result.saving_throw.success
    assert_equal 3, result.amount
  end

  test "half on a successful save rounds an odd amount down" do
    Random.srand(1)
    effect = Combat::EffectInstance.new(kind: :damage, roll_expression: "1d1+6", target_type: "target",
                                        save: { "ability" => "dexterity", "dc" => 1, "on_success" => "half" })

    result = Combat::EffectExecutor.call(effect:, actor: @fighter, target: Combat::Participant.new(player_characters(:aragorn_copy)))

    assert result.saving_throw.success
    assert_equal 7, result.roll_outcome.total
    assert_equal 3, result.amount
  end

  test "damage effect with a save negates damage entirely on success" do
    Random.srand(1) # 1d10 roll = 6, target's dexterity save total = 13
    effect = Combat::EffectInstance.new(
      kind: :damage,
      roll_expression: "1d10",
      target_type: "target",
      save: { "ability" => "dexterity", "dc" => 5, "on_success" => "negate" }
    )
    target = Combat::Participant.new(player_characters(:aragorn_copy))
    hp_before = target.current_hit_points

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    assert result.saving_throw.success
    assert_equal 0, result.amount
    assert_equal hp_before, result.hp_after
  end

  test "a target with a reroll of saving throws (Indomitable) rerolls a failed save and spends the use" do
    Random.srand(46) # 1d6 roll = 6; 1st constitution save total 7 (fails dc 8); reroll total 10 (succeeds)
    effect = Combat::EffectInstance.new(
      kind: :damage,
      roll_expression: "1d6",
      target_type: "target",
      save: { "ability" => "constitution", "dc" => 8, "on_success" => "half" }
    )
    target = Combat::Participant.new(player_characters(:fighter_indomitable_nine)) # constitution: 12 (mod +1)
    indomitable_id = class_features(:fighter_indomitable).id

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    assert result.saving_throw.rerolled
    assert result.saving_throw.success
    assert_equal 3, result.amount
    assert_equal 0, target.uses_left(indomitable_id)

    Random.srand(46) # the same failed save, no use left: no reroll
    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    refute result.saving_throw.rerolled
    refute result.saving_throw.success
  end

  test "a save that succeeds on the first attempt spends no reroll" do
    effect = Combat::EffectInstance.new(
      kind: :damage,
      roll_expression: "1d10",
      target_type: "target",
      save: { "ability" => "constitution", "dc" => 2, "on_success" => "half" } # any natural passes with +1
    )
    target = Combat::Participant.new(player_characters(:fighter_indomitable_nine))

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: target)

    refute result.saving_throw.rerolled
    assert_equal 1, target.uses_left(class_features(:fighter_indomitable).id)
  end

  # spell attack / spell save DC

  test "a spell attack that beats the target's AC deals damage and reports the attack roll" do
    result = cast_spell_effect(attack: "ranged_spell", target_armor_class: 0, seed: 2) # d20 = 9 (total 15), 1d10 = 9

    assert result.applied
    assert result.attack_roll.hit
    refute result.attack_roll.crit
    assert_equal 6, result.attack_roll.total - result.attack_roll.natural # proficiency +3, INT +3
    assert_equal 9, result.amount
    assert_equal [ 15, 0 ], [ result.attack_roll.total, result.attack_roll.armor_class ]
  end

  test "an effect's own attack_bonus replaces the sheet's, 0 included" do
    [ 0, 9 ].each do |attack_bonus|
      roll = cast_spell_effect(attack: "ranged_spell", attack_bonus:, seed: 2).attack_roll

      assert_equal attack_bonus, roll.total - roll.natural
    end
  end

  test "a spell attack that misses deals no damage" do
    result = cast_spell_effect(attack: "ranged_spell", target_armor_class: 100, seed: 2) # d20 = 9 (total 15)

    refute result.applied
    refute result.attack_roll.hit
    assert_equal 0, result.amount
    assert_equal result.hp_before, result.hp_after
  end

  test "a natural 20 on a spell attack always hits, even past the target's AC, and doubles the damage dice" do
    result = cast_spell_effect(attack: "ranged_spell", target_armor_class: 100, seed: 23) # d20 = 20 (total 26 < AC 100), then 2d10 = 7 + 9

    assert result.applied
    assert result.attack_roll.hit
    assert result.attack_roll.crit
    assert_equal 16, result.amount
    assert_equal [ [ "2d10" ], [ 7, 9 ] ], [ result.roll_outcome.dice, result.roll_outcome.rolls ]
  end

  test "a natural 1 on a spell attack always misses, even when the total beats the target's AC" do
    result = cast_spell_effect(attack: "ranged_spell", target_armor_class: 0, seed: 41) # d20 = 1 (total 7 > AC 0)

    refute result.applied
    refute result.attack_roll.hit
    refute result.attack_roll.crit
    assert_equal 0, result.amount
  end

  test "an effect without an attack type never rolls a spell attack" do
    assert_nil cast_spell_effect(attack: nil, target_armor_class: 100).attack_roll
  end

  test "a save whose dc is 'spell' uses the caster's spell save DC" do
    result = cast_spell_effect(save: { "ability" => "dexterity", "dc" => "spell", "on_success" => "half" })

    assert_equal 14, result.saving_throw.dc # 8 + 3 + 3
  end

  test "an unsupported attack type is rejected" do
    assert_raises(ArgumentError) do
      Combat::EffectInstance.new(kind: :damage, roll_expression: "1d10", target_type: "target", attack: "melee")
    end
  end

  test "heal effect without a save leaves saving_throw nil" do
    Random.srand(1)
    effect = Combat::EffectInstance.new(kind: :heal, roll_expression: "1d4", target_type: "self")

    result = Combat::EffectExecutor.call(effect: effect, actor: @fighter, target: @fighter)

    assert_nil result.saving_throw
  end

  private

    # Casts a 1d10 damage effect from an Eldritch Knight (level 5: proficiency +3, INT 16 = +3).
    def cast_spell_effect(attack: nil, attack_bonus: nil, save: nil, target_armor_class: 10, seed: nil)
      caster = PlayerCharacter.create!(
        name: "Caster", level: 5, player_class: player_classes(:fighter),
        martial_archetype: class_features(:fighter_eldritch_knight_archetype),
        combatant_attributes: { intelligence: 16, weapons_attributes: [ { name: "Espada", damage_dice: "1d8" } ] }
      )
      ClassLevelProgression.find_or_create_by!(player_class: caster.player_class, level: 5) do |progression|
        progression.proficiency_bonus = 3
      end
      player_characters(:aragorn_copy).combatant.update!(armor_class: target_armor_class)
      target = Combat::Participant.new(player_characters(:aragorn_copy))

      effect = Combat::EffectInstance.new(kind: :damage, roll_expression: "1d10", target_type: "target", attack:, attack_bonus:, save:)
      Random.srand(seed) if seed
      Combat::EffectExecutor.call(effect:, actor: Combat::Participant.new(caster), target:)
    end
end
