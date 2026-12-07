class ClassFeatureUnlock < ApplicationRecord
  include EffectPayloadValidation

  TARGETS = %w[self enemy ally].freeze
  # The PHB's costs of an activity in the turn's economy (declared only: the simulator does not charge them yet).
  ACTION_COSTS = %w[action bonus_action reaction].freeze
  # One status a maneuver applies to the target it hits (Distracting Strike), from Combat::Status's vocabulary.
  STATUS = { "kind" => Combat::Status::KINDS, "ends" => Combat::Status::ENDS }.freeze
  # A saving throw against the effect: dc a number or "spell" (the caster's spell save DC); on_success halves (rounded down) or negates.
  SAVE = { "ability" => AbilityScores::ABILITY_SCORE_COLUMNS, "dc" => [ 1..30, "spell" ], "on_success" => %w[half negate] }.freeze
  # What a grants_activity grants: one of them, or a list (Nimble Escape: disengage or hide).
  ACTIVITIES = %w[weapon_attack disengage hide].freeze

  # Every effect_payload kind => its required and optional fields, each with the values it accepts, as EffectPayloadValidation#value_problems reads them.
  # See .okf/models/class-feature-unlock.md (Effect vocabulary)
  EFFECT_KINDS = {
    "heal" => {
      required: { "roll" => String, "target" => TARGETS },
      optional: { "trigger" => %w[turn_start turn_end], "conditions" => Hash, "save" => SAVE }
    },
    "damage" => {
      required: { "roll" => String, "target" => TARGETS },
      optional: { "damage_type" => String, "attack" => %w[spell weapon], "attack_bonus" => Integer, "save" => SAVE, "applies_to" => %w[weapon_attack],
                  "statuses" => [ STATUS ], "trigger" => %w[turn_start turn_end], "conditions" => Hash }
    },
    # attack_bonus and armor_class: no feature declares them, the sheet holds the final values (Archery, Defense in).
    "modifier" => {
      required: { "modifier" => %w[attack_bonus armor_class damage_bonus critical_hit_threshold], "value" => Integer },
      optional: { "trigger" => %w[always], "target" => TARGETS }
    },
    # One more action on the turn (Action Surge); its uses are the feature's.
    "extra_action" => { required: {} },
    # +count+ activities at +as+ cost, once the turn's action casts a spell if +after+ (War Magic: cantrip; Improved: any_spell).
    "grants_activity" => {
      required: { "activity" => [ ACTIVITIES ], "count" => (1..), "as" => ACTION_COSTS },
      optional: { "after" => { "cast_with_action" => %w[cantrip any_spell] } }
    },
    # Rides along a hit (Eldritch Strike): the target's next save against the attacker's own spells has disadvantage, until +ends+.
    # Only the Status kind the engine applies on a hit (Combat::FeatureBook#rider): another one would validate and do nothing.
    "rider" => { required: { "event" => %w[weapon_hit], "applies" => Combat::Status::KINDS & %w[disadvantage_on_next_save], "against" => %w[own_spells],
                              "ends" => Combat::Status::ENDS } },
    # Reroll a +roll+ (Indomitable: a saving_throw) +when+ it failed, one die of an advantage/disadvantage pair; its uses are the feature's.
    "reroll" => { required: { "roll" => %w[saving_throw], "when" => %w[failed] } },
    # The pool whose uses every feature with the same resource_name spends (Combat Superiority's superiority dice).
    "resource_pool" => { required: {} },
    # Every attack of a monster's turn, its weapons' slugs in order; only: the one model that takes this kind.
    "multiattack" => { required: { "attacks" => Array }, only: "MonsterFeature" },
    # Advantage on a +roll+ +when+ its condition holds (Blood Frenzy: a weapon attack on a target below its maximum HP).
    "advantage" => { required: { "roll" => %w[weapon_attack], "when" => %w[target_wounded] }, only: "MonsterFeature" }
  }.freeze

  belongs_to :class_feature

  enum :action_type, [ :passive, :action, :bonus_action, :reaction, :no_action, :special ], prefix: true
  enum :recharge_type, [ :none, :short_rest, :long_rest, :short_or_long_rest, :turn, :round, :special ], prefix: true

  validates :level, presence: true, inclusion: { in: 1..20 }
  validates :level, uniqueness: { scope: :class_feature_id }
  validates :uses, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
end
