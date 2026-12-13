module Combat
  class FeatureBook
    def initialize(character)
      @character = character
    end

    def unlocks
      @character.feature_unlocks
    end

    def action_payload(feature)
      payload = @character.action_payload(feature)
      payload if payload && (!maneuver?(feature) || known_maneuver_ids.include?(feature.id))
    end

    def unlock_with(kind)
      unlocks.find { |unlock| effects[unlock.class_feature_id]&.dig("kind") == kind }
    end

    def rerolls(roll)
      unlocks.filter_map do |unlock|
        payload = effects[unlock.class_feature_id]
        next unless payload && payload["kind"] == "reroll" && payload["roll"] == roll.to_s

        Reroll.new(class_feature_id: unlock.class_feature_id, when: payload["when"])
      end
    end

    def weapon_attacks_after(spell)
      effects.each_value.filter_map do |payload|
        next unless payload && payload["kind"] == "grants_activity" && payload["activity"] == "weapon_attack"

        payload["count"] if payload.dig("after", "cast_with_action") == "any_spell" || (spell.cantrip? && payload.dig("after", "cast_with_action") == "cantrip")
      end.max
    end

    def rider(event:, applies:)
      unlock = unlocks.find do |candidate|
        payload = effects[candidate.class_feature_id]
        payload && payload["kind"] == "rider" && payload["event"] == event && payload["applies"] == applies
      end
      [ unlock.class_feature, effects[unlock.class_feature_id]["ends"] ] if unlock
    end

    # Maneuvers never carry uses of their own: they spend the superiority-dice pool.
    def resource_feature_id(feature)
      maneuver?(feature) ? @character.combat_superiority.id : feature.id
    end

    def initial_uses
      unlocks.each_with_object({}) do |unlock, uses|
        value = initial_uses_of(unlock.class_feature)
        uses[unlock.class_feature_id] = value unless value.nil?
      end
    end

    private

      def initial_uses_of(feature)
        case uses = feature.uses_at(@character.level)
        when Integer then uses
        when String then Combat::RollExpression.new(expression: uses).resolve(context: Combat::RollContext.new(actor: @character)).total.to_f.floor
        end
      end

      def effects
        @character.effect_payloads
      end

      def maneuver?(feature)
        feature.maneuver_of?(@character.combat_superiority)
      end

      def known_maneuver_ids
        @known_maneuver_ids ||= @character.known_maneuvers.pluck(:id).to_set
      end
  end
end
