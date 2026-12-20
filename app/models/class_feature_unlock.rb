class ClassFeatureUnlock < ApplicationRecord
  include EffectPayloadValidation

  TARGETS = %w[self enemy ally].freeze
  ACTION_COSTS = %w[action bonus_action reaction].freeze
  STATUS = { "kind" => Combat::Status::KINDS, "ends" => Combat::Status::ENDS }.freeze
  SAVE = { "ability" => AbilityScores::ABILITY_SCORE_COLUMNS, "dc" => [ 1..30, "spell" ], "on_success" => %w[half negate] }.freeze
  ACTIVITIES = %w[weapon_attack disengage hide].freeze

  EFFECT_KINDS = {
    "heal" => {
      voluntary: true,
      required: { "roll" => String, "target" => TARGETS },
      optional: { "trigger" => %w[turn_start turn_end], "when" => Hash, "save" => SAVE }
    },
    "damage" => {
      voluntary: true,
      required: { "roll" => String, "target" => TARGETS },
      optional: { "damage_type" => String, "attack" => %w[melee_spell ranged_spell], "range" => (1..), "attack_bonus" => Integer, "save" => SAVE, "applies_to" => %w[weapon_attack],
                  "statuses" => [ STATUS ], "trigger" => %w[turn_start turn_end], "when" => Hash }
    },
    # attack_bonus and armor_class: no feature declares them, the sheet holds the final values (Archery, Defense in).
    "modifier" => {
      voluntary: false,
      required: { "modifier" => %w[attack_bonus armor_class damage_bonus critical_hit_threshold], "value" => Integer },
      optional: { "trigger" => %w[always], "target" => TARGETS }
    },
    "extra_action" => { voluntary: true, required: {} },
    "grants_activity" => {
      voluntary: true,
      required: { "activity" => [ ACTIVITIES ], "count" => (1..), "as" => ACTION_COSTS },
      optional: { "after" => { "cast_with_action" => %w[cantrip any_spell] } }
    },
    # Only the Status kind the engine applies on a hit (Combat::FeatureBook#rider): another one would validate and do nothing.
    "rider" => { voluntary: false,
                 required: { "event" => %w[weapon_hit], "applies" => Combat::Status::KINDS & %w[disadvantage_on_next_save], "against" => %w[own_spells],
                             "ends" => Combat::Status::ENDS } },
    "reroll" => { voluntary: true, required: { "roll" => %w[saving_throw], "when" => %w[failed] } },
    "resource_pool" => { voluntary: false, required: {} },
    "multiattack" => { voluntary: true, required: { "attacks" => Array }, only: "MonsterFeature" },
    "advantage" => { voluntary: false, required: { "roll" => %w[weapon_attack], "when" => %w[target_wounded] }, only: "MonsterFeature" }
  }.freeze

  belongs_to :class_feature

  enum :action_type, [ :passive, :action, :bonus_action, :reaction, :no_action, :special ], prefix: true
  enum :recharge_type, [ :none, :short_rest, :long_rest, :short_or_long_rest, :turn, :round, :special ], prefix: true

  validates :level, presence: true, inclusion: { in: 1..20 }
  validates :level, uniqueness: { scope: :class_feature_id }
  validates :uses, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_nil: true
  validate :declares_its_uses, if: -> { errors.empty? }

  def self.voluntary?(payload)
    EFFECT_KINDS.dig(payload["kind"], :voluntary) && payload["trigger"].blank?
  end

  def uses=(value)
    self.unlimited_uses = value.to_s == "unlimited"
    super(unlimited_uses? ? nil : value)
  end

  private

    def declares_its_uses
      unlocks = ClassFeatureUnlock.where(class_feature:).where.not(id:).to_a << self
      payload = class_feature.effect_payload_at(level, unlocks)
      return if payload.nil? || class_feature.uses_at(level, unlocks)

      return unless payload["kind"] == "resource_pool" || (self.class.voluntary?(payload) && !class_feature.spends_a_pool_at?(level))

      errors.add(:uses, "must be declared at level #{level} of #{class_feature.slug}: a number, a formula or unlimited")
    end
end
