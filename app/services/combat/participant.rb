module Combat
  # Who fights in a simulation, built from a sheet it never writes (glossary: Participant): .okf/architecture/combat-simulator.md (Participant)
  class Participant
    # What the combat pipeline reads of whoever fights: the simulator, TurnRecord, EffectResolver (the weapon),
    # EffectExecutor (attack, AC, save DC), RollContext and SavingThrow (level, proficiency, ability modifiers).
    delegate :level, :initiative, :armor_class,
             :damage_dice, :damage_type, :attacks_per_action, :weapon_attack_bonus, :weapon_damage_modifier, :critical_hit_threshold,
             :proficiency_bonus, :spellcasting_feature, :spell_save_dc, :spell_attack_bonus, :spells, :gambits,
             :passive_effect_payloads, :defenses, :attack_options, :advantage_on_wounded?,
             *AbilityScores::ABILITY_SCORE_COLUMNS.map { |ability| :"#{ability}_modifier" },
             to: :character

    attr_reader :character, :max_hit_points, :current_hit_points, :feature_book, :statuses

    # The log's actor_id/target_id ("7-1" for a numbered copy): .okf/architecture/combat-simulator.md (Participant)
    def id = @copy ? "#{combatant_id}-#{@copy}" : combatant_id

    def name = @copy ? "#{character.name} #{@copy}" : character.name

    # The Combatant's id, every copy's alike and not the sheet's: the key of Combat::Simulator's hit_points:/gambits:.
    def combatant_id = character.combatant.id

    # max_hit_points: the sheet's by default; hit_points: the maximum by default; resources: { "uses" => { feature id => n }, "spell_slots" => { level => n } },
    # the sheet's maximum for any left out; copy: its number, nil when the sheet fights once; rolls uses: .okf/architecture/combat-simulator.md (Participant)
    def initialize(character, max_hit_points: nil, hit_points: nil, resources: nil, copy: nil)
      @character = character
      @copy = copy
      @max_hit_points = max_hit_points || character.max_hit_points
      @current_hit_points = hit_points || @max_hit_points
      @feature_book = FeatureBook.new(character)
      @uses = @feature_book.initial_uses.merge(resources.to_h.fetch("uses", {}).transform_keys(&:to_i))
      @available_spell_slots = character.spell_slots.merge(resources.to_h.fetch("spell_slots", {}).transform_keys(&:to_i))
      @statuses = []
    end

    def dead? = current_hit_points <= 0

    def wounded? = current_hit_points < max_hit_points

    # After the defenses: an immunity takes nothing, a resistance halves (rounded down), a vulnerability doubles.
    def take_damage(amount:, damage_type:)
      raise ArgumentError, "Amount must be a positive Integer" unless amount.is_a?(Integer) && amount.positive?

      @current_hit_points = [ current_hit_points - defenses.apply(amount, damage_type), 0 ].max
    end

    # Never past the maximum (from above it, healing brings it down to it).
    def heal(amount)
      @current_hit_points = [ current_hit_points + amount, max_hit_points ].min
    end

    # { spell level => slots left }, starting from the sheet's (PlayerCharacter#spell_slots).
    attr_reader :available_spell_slots

    # Spends a slot of the spell's level (none for a cantrip) and runs its effect.
    def cast_spell(spell, targets: [], disadvantage_on_save: false)
      spend_spell_slot!(spell.level) if spell.level.positive?

      ActionRunner.call(action: CombatAction.new(source_type: :spell, source_id: spell.id, actor: self, targets:), disadvantage_on_save:)
    end

    # Uses left of a limited feature, nil when unlimited.
    def uses_left(class_feature_id)
      @uses[class_feature_id]
    end

    def spend_use!(class_feature_id)
      uses = @uses[class_feature_id]
      @uses[class_feature_id] = [ uses - 1, 0 ].max if uses
    end

    # The Combat::Rerolls of +roll+ (:saving_throw) with a use left, in unlock order (FeatureBook#rerolls).
    def rerolls_for(roll)
      feature_book.rerolls(roll).reject { |reroll| uses_left(reroll.class_feature_id)&.<=(0) }
    end

    # Spends a use of each reroll the roll (a Combat::SavingThrow) used.
    def spend_rerolls!(roll)
      roll.rerolls_used.each { |reroll| spend_use!(reroll.class_feature_id) }
    end

    # This turn's Combat::ActionOptions: .okf/architecture/combat-simulator.md (Participant)
    # In a fixed order: a seed's random pick depends on it.
    def action_options
      options = attack_options

      feature_book.unlocks.each do |unlock|
        feature = unlock.class_feature
        payload = feature_book.action_payload(feature)
        next unless payload

        uses = uses_left(feature_book.resource_feature_id(feature))
        next if uses.is_a?(Integer) && uses <= 0

        options << ActionOption.new(type: :class_feature, class_feature: feature, payload:, uses_remaining: uses)
      end

      spells.each do |spell|
        next if spell.effect_payload.blank?
        next unless spell.cantrip? || available_spell_slots[spell.level].to_i.positive?

        options << ActionOption.new(type: :cast_spell, spell:, payload: spell.effect_payload.deep_stringify_keys)
      end

      options
    end

    # Action Surge as an option (Combat::GambitPolicy's gambit action, Combat::TurnExecutor's random surge):
    # unlocked and with a use left or unlimited, else nil.
    def action_surge_option
      unlock = feature_book.unlock_with("extra_action")
      return unless unlock

      uses = uses_left(unlock.class_feature_id)
      ActionOption.new(type: :action_surge, class_feature: unlock.class_feature, uses_remaining: uses) unless uses&.<=(0)
    end

    # Runs the self-targeted heal and damage passives of the trigger ("turn_start", "turn_end") whose HP
    # limits (the payload's "when") hold; returns their EffectExecutor results.
    def apply_turn_passives!(trigger:)
      passive_effect_payloads(trigger:).filter_map do |payload|
        next unless payload["kind"].in?(%w[heal damage]) && passive_applies?(payload["when"])

        effect = EffectInstance.from_payload(payload)
        EffectExecutor.call(effect:, actor: self, target: self) if effect.target_type == "self"
      end
    end

    # At most one status per kind and source: applied again by the same source, it renews (replaces) the old one.
    def add_status(status)
      statuses.reject! { |held| held.kind == status.kind && held.source.equal?(status.source) }
      statuses << status
    end

    # Removes and returns every status of the kind (not_from: applied by anyone but that participant; from: by
    # that one only).
    def take_statuses(kind, not_from: nil, from: nil)
      return [] if statuses.empty?

      taken, @statuses = statuses.partition { |status| status_matches?(status, kind, not_from:, from:) }
      taken
    end

    def status?(kind, not_from: nil, from: nil)
      statuses.any? { |status| status_matches?(status, kind, not_from:, from:) }
    end

    # The source's turn starts or ends (Combat::Encounter): the statuses it applied that end then (+ends+) go.
    def expire_statuses!(source:, ends:)
      statuses.reject! { |status| status.ends == ends && status.source.equal?(source) }
    end

    # The source's turn starts: the statuses it applied that end at the end of its next turn now end at the end of this one.
    def shorten_statuses!(source:)
      statuses.map! { |status| status.ends == "source_next_turn_end" && status.source.equal?(source) ? status.with(ends: "source_turn_end") : status }
    end

    private

      def status_matches?(status, kind, not_from:, from:)
        status.kind == kind && !(not_from && status.source.equal?(not_from)) && (from.nil? || status.source.equal?(from))
      end

      def spend_spell_slot!(spell_level)
        remaining = available_spell_slots[spell_level].to_i
        raise "No level #{spell_level} spell slots remaining for #{name}" if remaining <= 0

        available_spell_slots[spell_level] = remaining - 1
      end

      def passive_applies?(limits)
        cond = (limits || {}).deep_stringify_keys
        hp = current_hit_points

        return false if cond.key?("current_hp_gt") && !(hp > cond["current_hp_gt"].to_i)
        return false if cond.key?("current_hp_gte") && !(hp >= cond["current_hp_gte"].to_i)
        return false if cond.key?("current_hp_lt") && !(hp < cond["current_hp_lt"].to_i)
        return false if cond.key?("current_hp_lte") && !(hp <= cond["current_hp_lte"].to_i)

        !cond.key?("current_hp_lte_max_hp_fraction") || hp <= max_hit_points.to_i * cond["current_hp_lte_max_hp_fraction"].to_f
      end
  end
end
