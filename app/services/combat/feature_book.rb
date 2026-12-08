module Combat
  # What a combatant knows how to do, read-only (glossary: Feature book): .okf/architecture/combat-simulator.md (Feature book)
  class FeatureBook
    def initialize(character)
      @character = character
    end

    # The highest unlock at or below the character's level of every feature it has (PlayerCharacter#feature_unlocks).
    def unlocks
      @character.feature_unlocks
    end

    # The feature's effect if the character can choose it as a turn action (PlayerCharacter#action_payload).
    # Nil when it cannot: not unlocked, no action effect at its level, or a maneuver it has not learned.
    def action_payload(feature)
      payload = @character.action_payload(feature)
      payload if payload && (!maneuver?(feature) || known_maneuver_ids.include?(feature.id))
    end

    # The unlock of the feature whose effect at the character's level is of +kind+, or nil: the simulator runs
    # "extra_action" (Action Surge) by a rule of its own, spending the feature's uses.
    def unlock_with(kind)
      unlocks.find { |unlock| effects[unlock.class_feature_id]&.dig("kind") == kind }
    end

    # The Combat::Rerolls of +roll+ ("saving_throw", Indomitable) the character has, in unlock order, uses aside.
    def rerolls(roll)
      unlocks.filter_map do |unlock|
        payload = effects[unlock.class_feature_id]
        next unless payload && payload["kind"] == "reroll" && payload["roll"] == roll.to_s

        Reroll.new(class_feature_id: unlock.class_feature_id, when: payload["when"])
      end
    end

    # How many weapon attacks casting +spell+ as the turn's action grants (a grants_activity, War Magic), or nil:
    # after cast_with_action any_spell, any spell; after cantrip, only a cantrip. The most, if several apply.
    def weapon_attacks_after(spell)
      effects.each_value.filter_map do |payload|
        next unless payload && payload["kind"] == "grants_activity" && payload["activity"] == "weapon_attack"

        payload["count"] if payload.dig("after", "cast_with_action") == "any_spell" || (spell.cantrip? && payload.dig("after", "cast_with_action") == "cantrip")
      end.max
    end

    # The feature that rides +applies+ along every +event+ (Eldritch Strike: disadvantage_on_next_save on weapon_hit)
    # and the status's declared end (Combat::Status::ENDS): [feature, ends], or nil.
    def rider(event:, applies:)
      unlock = unlocks.find do |candidate|
        payload = effects[candidate.class_feature_id]
        payload && payload["kind"] == "rider" && payload["event"] == event && payload["applies"] == applies
      end
      [ unlock.class_feature, effects[unlock.class_feature_id]["ends"] ] if unlock
    end

    # The feature whose uses +feature+ spends: a maneuver (ClassFeature#maneuver_of?) spends the shared
    # superiority-dice pool, since maneuvers never carry uses of their own; anything else its own.
    def resource_feature_id(feature)
      maneuver?(feature) ? @character.combat_superiority.id : feature.id
    end

    # { class_feature_id => uses } at the start of combat, for features with limited uses (ClassFeature#uses_at
    # the character's level; a uses_formula by Combat::RollExpression, floored). A formula with dice rolls them.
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
