module Combat
  class GambitPolicy
    def initialize(encounter:, rng:, gambits: nil)
      @encounter = encounter
      @rng = rng
      @settings = gambits
      @labels = {}.compare_by_identity
      @rules = {}
    end

    def rules_for(actor)
      @rules[actor.combatant_id] ||= if @settings
        @settings.fetch(actor.combatant_id.to_s, []).sort_by { |rule| rule["position"] }.select { |rule| rule["enabled"] }.map do |rule|
          Gambit.new(rule.slice(*Gambit::SNAPSHOT_ATTRIBUTES)).tap { |gambit| @labels[gambit] = rule["label"] }
        end
      else
        actor.gambits.select(&:enabled?).sort_by(&:position)
      end
    end

    def choose(actor:, options:, surging: false)
      surge = actor.action_surge_option unless surging
      options += [ surge ] if surge

      rules_for(actor).each do |gambit|
        matching = options.select { |candidate| action_of?(gambit, candidate) }
        option = matching.many? ? matching.sample(random: @rng) : matching.first
        next unless option
        next if gambit.criterion_resource_at_least? && !resource_at_least?(actor, option, gambit.criterion_value)

        target = target(actor:, gambit:)
        return option.with(target:, gambit:) if target
      end

      nil
    end

    def target(actor:, gambit:)
      pool = case gambit.target
      when "self" then [ actor ]
      when "ally" then @encounter.allies_of(actor)
      when "enemy" then @encounter.enemies_of(actor)
      end
      candidates = @encounter.initiative_order.select { |participant| pool.include?(participant) && !participant.dead? }

      fitting = case gambit.criterion
      when "any", "resource_at_least" then candidates # the resource is checked in #choose
      when "hp_below" then candidates.select { |participant| participant.current_hit_points * 100 < gambit.criterion_value * participant.max_hit_points }
      when "hp_above" then candidates.select { |participant| participant.current_hit_points * 100 > gambit.criterion_value * participant.max_hit_points }
      when "lowest_hp" then return candidates.min_by(&:current_hit_points)
      when "highest_hp" then return candidates.max_by(&:current_hit_points)
      when "marked" then candidates.select { |participant| participant.status?("next_attack_advantage", not_from: actor) }
      when "unmarked" then candidates.select { |participant| !participant.status?("next_attack_advantage", not_from: actor) }
      else raise ArgumentError, "Unsupported gambit criterion: #{gambit.criterion.inspect}"
      end
      fitting.sample(random: @rng)
    end

    def log(gambit)
      { position: gambit.position, rule: @labels[gambit] || gambit.label }
    end

    private

      def action_of?(gambit, option)
        case gambit.action_kind
        when "attack" then option.type == :attack && (gambit.weapon_id.nil? || option.weapons.map(&:id) == [ gambit.weapon_id ])
        when "class_feature" then option.class_feature&.id == gambit.class_feature_id
        when "spell" then option.spell? && option.spell.id == gambit.spell_id
        when "monster_feature" then option.monster_feature&.id == gambit.monster_feature_id
        end
      end

      def resource_at_least?(actor, option, minimum)
        remaining = option.spell? ? actor.available_spell_slots[option.spell.level].to_i : option.uses_remaining
        !remaining.is_a?(Integer) || remaining >= minimum
      end
  end
end
