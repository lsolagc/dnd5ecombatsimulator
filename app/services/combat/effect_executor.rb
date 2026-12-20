module Combat
  class EffectExecutor
    Result = Data.define(:kind, :applied, :amount, :hp_before, :hp_after, :roll_outcome, :saving_throw, :attack_roll)
    AttackRoll = Data.define(:natural, :total, :armor_class, :hit, :crit)

    SPELL_SAVE_DC = "spell"

    def self.call(effect:, actor:, target:, disadvantage_on_save: false, crit: false, advantage: false, disadvantage: false)
      new(effect:, actor:, target:, disadvantage_on_save:, crit:, advantage:, disadvantage:).execute
    end

    def initialize(effect:, actor:, target:, disadvantage_on_save: false, crit: false, advantage: false, disadvantage: false)
      @effect               = effect
      @actor                = actor
      @target               = target
      @disadvantage_on_save = disadvantage_on_save
      @crit                 = crit
      @advantage            = advantage
      @disadvantage         = disadvantage
    end

    def execute
      actual_target = resolve_target

      case @effect.kind
      when :heal   then execute_heal(actual_target)
      when :damage then execute_damage(actual_target)
      else
        raise ArgumentError, "Unknown effect kind: #{@effect.kind}"
      end
    end

    private

      def resolve_target
        @effect.target_type == "self" ? @actor : @target
      end

      def execute_heal(target)
        hp_before                = target.current_hit_points
        roll_outcome             = roll_for_effect
        full_amount              = [ roll_outcome.total, 0 ].max
        amount, saving_throw     = apply_save(full_amount:, target:)
        hp_after                 = target.heal(amount)

        Result.new(
          kind:         :heal,
          applied:      true,
          amount:       amount,
          hp_before:    hp_before,
          hp_after:     hp_after,
          roll_outcome: roll_outcome,
          saving_throw: saving_throw,
          attack_roll:  nil
        )
      end

      def execute_damage(target)
        hp_before             = target.current_hit_points
        attack_roll           = roll_attack(target) if @effect.attack
        missed                = attack_roll && !attack_roll.hit
        roll_outcome          = roll_for_effect(crit: attack_roll&.crit || @crit)
        full_amount           = missed ? 0 : [ roll_outcome.total, 0 ].max
        amount, saving_throw  = apply_save(full_amount:, target:)
        damage_type           = (@effect.damage_type || "bludgeoning").to_sym

        target.take_damage(amount: amount, damage_type: damage_type) if amount.positive?

        Result.new(
          kind:         :damage,
          applied:      !missed,
          amount:       amount,
          hp_before:    hp_before,
          hp_after:     target.current_hit_points,
          roll_outcome: roll_outcome,
          saving_throw: saving_throw,
          attack_roll:  attack_roll
        )
      end

      def roll_for_effect(crit: false)
        context = RollContext.new(actor: @actor, target: @target)
        RollExpression.new(expression: @effect.roll_expression).resolve(context:, crit: !!crit)
      end

      def roll_attack(target)
        weapon = @effect.attack == "weapon"
        roll = Dice.d20(modifier: @effect.attack_bonus || (weapon ? @actor.weapon_attack_bonus : @actor.spell_attack_bonus))
        roll = @advantage ? roll.with_advantage : roll.with_disadvantage if @advantage ^ @disadvantage
        armor_class = target.armor_class

        AttackRoll.new(natural: roll.natural, total: roll.total, armor_class:,
                       hit: Dice.hit?(natural: roll.natural, total: roll.total, armor_class:),
                       crit: roll.natural >= (weapon ? @actor.critical_hit_threshold : 20))
      end

      def apply_save(full_amount:, target:)
        save = @effect.save
        return [ full_amount, nil ] unless save

        # The one place a save's rerolls are decided and spent, whatever the action.
        saving_throw = SavingThrow.new(actor: target, ability: save.fetch("ability"), dc: save_dc(save), disadvantage: @disadvantage_on_save,
                                       rerolls: target.rerolls_for(:saving_throw))
        target.spend_rerolls!(saving_throw)
        return [ full_amount, saving_throw ] unless saving_throw.success

        amount =
          case save["on_success"]
          when "negate" then 0
          when "half"   then full_amount / 2
          else full_amount
          end

        [ amount, saving_throw ]
      end

      def save_dc(save)
        save.fetch("dc") == SPELL_SAVE_DC ? @actor.spell_save_dc : save.fetch("dc")
      end
  end
end
