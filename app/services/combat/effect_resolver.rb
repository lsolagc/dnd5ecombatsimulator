module Combat
  class EffectResolver
    def self.call(action:)
      new(action:).call
    end

    def initialize(action:)
      @action = action
    end

    def call
      case @action.source_type
      when :class_feature
        resolve_class_feature
      when :spell
        resolve_spell
      when :attack
        resolve_attack
      else
        raise ArgumentError, "Unsupported source_type: #{@action.source_type}"
      end
    end

    private

      def resolve_attack
        actor = @action.actor
        @action.context.fetch(:weapons).map do |weapon|
          EffectInstance.new(kind: :damage, roll_expression: actor.weapon_damage_roll(weapon), target_type: "enemy", damage_type: weapon.damage_type,
                             attack: weapon.attack_type, attack_bonus: actor.weapon_attack_bonus(weapon))
        end
      end

      def resolve_spell
        spell = Spell.find(@action.source_id)

        raise "No effect_payload defined for spell '#{spell.name}'" if spell.effect_payload.blank?

        [ EffectInstance.from_payload(spell.effect_payload) ]
      end

      def resolve_class_feature
        feature = ClassFeature.find(@action.source_id)
        actor   = @action.actor
        level   = actor.respond_to?(:level) ? actor.level : 1

        payload = feature.effect_payload_at(level)

        raise "No effect_payload defined for '#{feature.name}' at level #{level}" if payload.nil?
        raise "'#{feature.name}' has no heal or damage effect at level #{level}" unless payload["kind"].in?(%w[heal damage])

        [ EffectInstance.from_payload(payload) ]
      end
  end
end
