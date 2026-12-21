module Combat
  class Participant
    delegate :level, :initiative, :armor_class,
             :weapons, :attacks_per_action, :weapon_attack_bonus, :weapon_damage_roll, :critical_hit_threshold,
             :proficiency_bonus, :spellcasting_feature, :spell_save_dc, :spell_attack_bonus, :spells, :gambits,
             :passive_effect_payloads, :defenses, :attack_options, :advantage_on_wounded?,
             *AbilityScores::ABILITY_SCORE_COLUMNS.map { |ability| :"#{ability}_modifier" },
             to: :character

    attr_reader :character, :max_hit_points, :current_hit_points, :feature_book, :statuses, :melee_reach

    def id = @id ||= @copy ? "#{combatant_id}-#{@copy}" : combatant_id

    def name = @copy ? "#{character.name} #{@copy}" : character.name

    # The Combatant's, not the sheet's: the key of Combat::Simulator's hit_points:/gambits:.
    def combatant_id = character.combatant.id

    def initialize(character, max_hit_points: nil, hit_points: nil, resources: nil, copy: nil)
      @character = character
      @copy = copy
      @max_hit_points = max_hit_points || character.max_hit_points
      @current_hit_points = hit_points || @max_hit_points
      @feature_book = FeatureBook.new(character)
      @uses = @feature_book.initial_uses.merge(resources.to_h.fetch("uses", {}).transform_keys(&:to_i))
      @available_spell_slots = character.spell_slots.merge(resources.to_h.fetch("spell_slots", {}).transform_keys(&:to_i))
      @statuses = []
      @melee_reach = weapons.select(&:melee_weapon?).map(&:range).max
    end

    def dead? = current_hit_points <= 0

    def wounded? = current_hit_points < max_hit_points

    def take_damage(amount:, damage_type:)
      raise ArgumentError, "Amount must be a positive Integer" unless amount.is_a?(Integer) && amount.positive?

      @current_hit_points = [ current_hit_points - defenses.apply(amount, damage_type), 0 ].max
    end

    def heal(amount)
      @current_hit_points = [ current_hit_points + amount, max_hit_points ].min
    end

    attr_reader :available_spell_slots

    def cast_spell(spell, targets: [], disadvantage_on_save: false)
      spend_spell_slot!(spell.level) if spell.level.positive?

      ActionRunner.call(action: CombatAction.new(source_type: :spell, source_id: spell.id, actor: self, targets:), disadvantage_on_save:)
    end

    def uses_left(class_feature_id)
      @uses[class_feature_id]
    end

    def spend_use!(class_feature_id)
      uses = @uses[class_feature_id]
      @uses[class_feature_id] = [ uses - 1, 0 ].max if uses
    end

    def rerolls_for(roll)
      feature_book.rerolls(roll).reject { |reroll| uses_left(reroll.class_feature_id)&.<=(0) }
    end

    def spend_rerolls!(roll)
      roll.rerolls_used.each { |reroll| spend_use!(reroll.class_feature_id) }
    end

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

    def action_surge_option
      unlock = feature_book.unlock_with("extra_action")
      return unless unlock

      uses = uses_left(unlock.class_feature_id)
      ActionOption.new(type: :action_surge, class_feature: unlock.class_feature, uses_remaining: uses) unless uses&.<=(0)
    end

    def apply_turn_passives!(trigger:)
      passive_effect_payloads(trigger:).filter_map do |payload|
        next unless payload["kind"].in?(%w[heal damage]) && passive_applies?(payload["when"])

        effect = EffectInstance.from_payload(payload)
        EffectExecutor.call(effect:, actor: self, target: self) if effect.target_type == "self"
      end
    end

    def add_status(status)
      statuses.reject! { |held| held.kind == status.kind && held.source.equal?(status.source) }
      statuses << status
    end

    def take_statuses(kind, not_from: nil, from: nil)
      return [] if statuses.empty?

      taken, @statuses = statuses.partition { |status| status_matches?(status, kind, not_from:, from:) }
      taken
    end

    def status?(kind, not_from: nil, from: nil)
      statuses.any? { |status| status_matches?(status, kind, not_from:, from:) }
    end

    def expire_statuses!(source:, ends:)
      statuses.reject! { |status| status.ends == ends && status.source.equal?(source) }
    end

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
