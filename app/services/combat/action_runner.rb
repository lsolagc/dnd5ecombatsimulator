module Combat
  class ActionRunner
    def self.call(action:, disadvantage_on_save: false, crit: false)
      effects = EffectResolver.call(action:)

      effects.map do |effect|
        target = effect.target_type == "self" ? action.actor : action.targets.first
        EffectExecutor.call(effect:, actor: action.actor, target:, disadvantage_on_save:, crit:)
      end
    end

    def self.attack(action:, next_target:, advantage_against: ->(_target) { false }, disadvantage_against: ->(_target) { false },
                    attacks: action.actor.attacks_per_action)
      effects = EffectResolver.call(action:)
      made = []

      (effects * [ attacks.to_i, 1 ].max).each do |effect|
        target = next_target.call
        break if target.nil?

        advantage = advantage_against.call(target)
        disadvantage = disadvantage_against.call(target)
        result = EffectExecutor.call(effect:, actor: action.actor, target:, advantage:, disadvantage:)
        yield target, result, advantage, disadvantage if block_given?
        made << [ target, result, advantage, disadvantage ]
      end

      made
    end
  end
end
