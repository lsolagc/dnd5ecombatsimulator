module Combat
  # Runs the pipeline, CombatAction → EffectResolver → EffectExecutor: one EffectExecutor::Result per EffectInstance.
  class ActionRunner
    def self.call(action:, disadvantage_on_save: false, crit: false)
      effects = EffectResolver.call(action:)

      effects.map do |effect|
        target = effect.target_type == "self" ? action.actor : action.targets.first
        EffectExecutor.call(effect:, actor: action.actor, target:, disadvantage_on_save:, crit:)
      end
    end

    # The Attack action: up to +attacks+ times each of the action's weapons, every attack at next_target's pick (nil ends it),
    # yielding and returning each [target, result, advantage]. See .okf/architecture/combat-effect-pipeline.md (Contract)
    def self.attack(action:, next_target:, advantage_against: ->(_target) { false }, attacks: action.actor.attacks_per_action)
      effects = EffectResolver.call(action:)
      made = []

      (effects * [ attacks.to_i, 1 ].max).each do |effect|
        target = next_target.call
        break if target.nil?

        advantage = advantage_against.call(target)
        result = EffectExecutor.call(effect:, actor: action.actor, target:, advantage:)
        yield target, result, advantage if block_given?
        made << [ target, result, advantage ]
      end

      made
    end
  end
end
