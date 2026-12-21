module Combat
  class TurnExecutor
    RANDOM_GAMBIT = "aleatório"
    IDLE_GAMBIT = "nenhum aplicável: parado"

    def initialize(encounter:, rng:, policy:)
      @encounter = encounter
      @rng = rng
      @policy = policy
    end

    def take_turn(actor, round:, turn:)
      return gambit_turns(actor:, round:, turn:) if @policy.rules_for(actor).any?

      records = []
      options = actor.action_options
      if options.any?
        option = choose_at_random(actor:, options:)
        records << run(actor:, option:, round:, turn:).with(gambit: RANDOM_GAMBIT)
        bonus = war_magic_turn(actor:, option:, round:, turn:)
        records << bonus if bonus
      end

      extra = action_surge_turn(actor:, round:, turn:)
      records << extra if extra
      records
    end

    def run(actor:, option:, round:, turn:)
      case option.type
      when :attack
        attack(actor:, round:, turn:, weapons: option.weapons, gambit: option.gambit)
      when :class_feature
        if option.maneuver?
          attack(actor:, round:, turn:, maneuver: option, gambit: option.gambit)
        else
          use_feature(actor:, option:, round:, turn:)
        end
      when :cast_spell
        cast_spell(actor:, option:, round:, turn:)
      else
        raise ArgumentError, "Unsupported action type: #{option.type}"
      end
    end

    def war_magic_turn(actor:, option:, round:, turn:)
      attacks = actor.feature_book.weapon_attacks_after(option.spell) if option.spell?
      return nil unless attacks

      if option.chosen_by_gambit?
        spell_target = option.target
        focus = @encounter.enemies_of(actor).include?(spell_target) && !spell_target.dead? ? spell_target : @encounter.first_living_enemy(actor)
      end
      gambit = option.chosen_by_gambit? ? @policy.log(option.gambit) : RANDOM_GAMBIT
      attack(actor:, round:, turn:, focus:, attacks:).with(bonus: true, gambit:)
    end

    def action_surge_turn(actor:, round:, turn:)
      return nil if @encounter.over?

      surge = actor.action_surge_option
      return nil unless surge

      options = actor.action_options
      return nil if options.empty?

      option = options.sample(random: @rng)
      actor.spend_use!(surge.class_feature.id)
      run(actor:, option:, round:, turn:).with(extra: true, gambit: RANDOM_GAMBIT)
    end

    def choose_at_random(actor:, options:)
      spell_options = options.select(&:spell?)
      if actor.spellcasting_feature.present? && spell_options.any?
        other_options = options - spell_options
        (@rng.rand < 0.5 ? other_options : spell_options).sample(random: @rng)
      else
        options.sample(random: @rng)
      end
    end

    def random_target(actor:, payload:)
      candidates = case payload["target"]
      when "self" then [ actor ]
      when "enemy" then @encounter.alive(@encounter.enemies_of(actor))
      when "ally" then @encounter.alive(@encounter.allies_of(actor))
      else raise ArgumentError, "Unsupported target: #{payload["target"].inspect}"
      end

      candidates.sample(random: @rng)
    end

    private

      # No draw for a single weapon: a one-weapon sheet keeps the draw sequence it had before the weapon list.
      def pick(choices) = choices.to_a.then { it.many? ? it.sample(random: @rng) : it.first }

      def gambit_turns(actor:, round:, turn:, surging: false, extra: false)
        return [] if @encounter.over?

        option = @policy.choose(actor:, options: actor.action_options, surging:)
        return [ idle_turn(actor:, round:, turn:).with(extra:) ] unless option

        if option.action_surge?
          actor.spend_use!(option.class_feature.id)
          marker = idle_turn(actor:, round:, turn:).with(action: { type: :action_surge }, gambit: @policy.log(option.gambit))
          return [ marker,
                   *gambit_turns(actor:, round:, turn:, surging: true),
                   *gambit_turns(actor:, round:, turn:, surging: true, extra: true) ]
        end

        return [ gambit_turn(actor:, option:, round:, turn:).with(extra: true) ] if extra

        [ gambit_turn(actor:, option:, round:, turn:),
          (war_magic_turn(actor:, option:, round:, turn:) unless @encounter.over?) ].compact
      end

      def gambit_turn(actor:, option:, round:, turn:)
        run(actor:, option:, round:, turn:).with(gambit: @policy.log(option.gambit))
      end

      def idle_turn(actor:, round:, turn:)
        record(actor:, round:, turn:, action: { type: :idle }, gambit: IDLE_GAMBIT)
      end

      def attack(actor:, round:, turn:, weapons: nil, maneuver: nil, gambit: nil, focus: nil, attacks: actor.attacks_per_action)
        enemy_party = @encounter.enemies_of(actor)
        entries = []
        pending_maneuver = maneuver
        weapons ||= [ pick(actor.weapons) ]

        choose_target = lambda do
          if gambit
            @policy.target(actor:, gambit:) || @encounter.first_living_enemy(actor)
          elsif focus
            focus.dead? ? @encounter.first_living_enemy(actor) : focus
          else
            @encounter.alive(enemy_party).sample(random: @rng)
          end
        end
        next_target = lambda do
          choose_target.call.tap do |target|
            weapon = weapons[entries.size % weapons.size]
            @encounter.engagement.approach(actor, target, weapon.range) if target && weapon.melee_weapon?
          end
        end
        action = CombatAction.new(source_type: :attack, source_id: nil, actor:, context: { weapons: })

        advantage_against = ->(target) { target.take_statuses("next_attack_advantage", not_from: actor).any? || (actor.advantage_on_wounded? && target.wounded?) }
        ActionRunner.attack(action:, next_target:, attacks:, advantage_against:) do |target, result, advantage, disadvantage|
          riders = []
          if result.attack_roll.hit
            eldritch_strike, ends = actor.feature_book.rider(event: "weapon_hit", applies: "disadvantage_on_next_save")
            if eldritch_strike
              target.add_status(Status.new(kind: "disadvantage_on_next_save", source: actor, ends:))
              riders << Rider.for(feature: eldritch_strike, statuses: [ "disadvantage_on_next_save" ])
            end
            if pending_maneuver
              riders << apply_maneuver_rider(actor:, target:, maneuver: pending_maneuver, crit: result.attack_roll.crit)
              pending_maneuver = nil
            end
          end

          weapon = weapons[entries.size % weapons.size]
          effect = TurnRecord.serialize_results([ result ]).first.except(:kind, :applied)
          entries << { kind: :attack, target_id: target.id, target_name: target.name, weapon_slug: weapon.slug, weapon_name: weapon.name, advantage:, disadvantage:, riders: riders.map(&:to_h), **effect }
        end

        record(actor:, round:, turn:, action: { type: :attack, riders: maneuver && [ Rider.for(feature: maneuver.class_feature).to_h ] }.compact, results: entries)
      end

      # ponytail: the maneuver die is its own damage instance (own log line and resistance rounding); merge if it distorts a metric.
      def apply_maneuver_rider(actor:, target:, maneuver:, crit:)
        feature = maneuver.class_feature
        action = CombatAction.new(source_type: :class_feature, source_id: feature.id, actor:, targets: [ target ])
        results = ActionRunner.call(action:, crit:)
        actor.spend_use!(actor.feature_book.resource_feature_id(feature))

        statuses = maneuver.payload.fetch("statuses", [])
        statuses.each { |status| target.add_status(Status.new(kind: status["kind"], source: actor, ends: status["ends"])) }

        Rider.for(feature:, effect: TurnRecord.serialize_results(results).first.compact, statuses: statuses.pluck("kind"))
      end

      def use_feature(actor:, option:, round:, turn:)
        feature = option.class_feature
        payload = option.payload
        target = option.chosen_by_gambit? ? option.target : random_target(actor:, payload:)

        action = CombatAction.new(source_type: :class_feature, source_id: feature.id, actor:, targets: target.nil? ? [] : [ target ])

        results = ActionRunner.call(action:)
        actor.spend_use!(actor.feature_book.resource_feature_id(feature))

        record(actor:, round:, turn:, results: TurnRecord.serialize_results(results), action: {
          type: :class_feature,
          feature_id: feature.id,
          feature_slug: feature.slug,
          feature_name: feature.name,
          target_type: payload["target"]
        })
      end

      def cast_spell(actor:, option:, round:, turn:)
        spell = option.spell
        payload = option.payload
        target = option.chosen_by_gambit? ? option.target : random_target(actor:, payload:)

        @encounter.engagement.approach(actor, target, payload["range"]) if target && payload["attack"] == "melee_spell"
        disadvantage_on_save = payload["save"].present? && target&.take_statuses("disadvantage_on_next_save", from: actor).present?

        results = actor.cast_spell(spell, targets: [ target ].compact, disadvantage_on_save:)

        record(actor:, round:, turn:, results: TurnRecord.serialize_results(results), action: {
          type: :cast_spell,
          spell_id: spell.id,
          spell_slug: spell.slug,
          spell_name: spell.name,
          target_type: payload["target"]
        })
      end

      def record(actor:, round:, turn:, **entry)
        TurnRecord.for(actor:, party: @encounter.party_for(actor), round:, turn:, engaged_with: @encounter.engagement.snapshot, **entry)
      end
  end
end
