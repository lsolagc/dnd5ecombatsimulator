module Combat
  class EffectInstance
    ATTACK_TYPES = %w[melee_weapon ranged_weapon melee_spell ranged_spell].freeze

    attr_reader :kind, :roll_expression, :target_type, :damage_type, :save, :attack, :attack_bonus

    def initialize(kind:, roll_expression:, target_type:, damage_type: nil, save: nil, attack: nil, attack_bonus: nil)
      raise ArgumentError, "Unsupported attack type: #{attack.inspect}" unless attack.nil? || ATTACK_TYPES.include?(attack.to_s)

      @attack          = attack&.to_s
      @attack_bonus    = attack_bonus
      @kind            = kind.to_sym
      @roll_expression = roll_expression
      @target_type     = target_type.to_s
      @damage_type     = damage_type
      @save            = save&.deep_stringify_keys
    end

    def weapon_attack? = attack.in?(Weapon.attack_types.keys)

    def self.from_payload(payload)
      new(
        kind:            payload.fetch("kind"),
        roll_expression: payload.fetch("roll"),
        target_type:     payload.fetch("target"),
        damage_type:     payload["damage_type"],
        save:            payload["save"],
        attack:          payload["attack"],
        attack_bonus:    payload["attack_bonus"]
      )
    end
  end
end
