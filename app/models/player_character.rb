class PlayerCharacter < ApplicationRecord
  include AbilityScores
  include CombatantBehavior
  include GambitOwner

  belongs_to :player_class
  belongs_to :martial_archetype, class_name: "ClassFeature", optional: true
  belongs_to :fighting_style, class_name: "ClassFeature", optional: true
  delegate :hit_die, :spellcasting_modifier, to: :player_class

  validate :martial_archetype_matches_player_class
  validate :fighting_style_matches_player_class
  validate :has_a_weapon

  has_one :combatant, as: :combatable, touch: true
  behave_as_combatant
  delegate_ability_scores_to :combatant
  accepts_nested_attributes_for :combatant

  has_many :player_character_spells, dependent: :destroy
  # In the order they were learned: the simulator's random picks follow it, so the same seed replays.
  has_many :spells, -> { order("player_character_spells.id") }, through: :player_character_spells

  has_many :player_character_maneuvers, dependent: :destroy
  has_many :known_maneuvers, through: :player_character_maneuvers, source: :maneuver

  MAX_HIT_POINTS_INPUT_CEILING = 2_147_483_647

  attr_accessor :max_hit_points_input

  validates :max_hit_points_input, numericality: {
    only_integer: true,
    greater_than: 0,
    less_than_or_equal_to: MAX_HIT_POINTS_INPUT_CEILING
  }, allow_blank: true

  before_create :setup_hit_points
  before_update :apply_hit_points_override, if: -> { max_hit_points_input.present? }

  def setup_hit_points
    return apply_hit_points_override if max_hit_points_input.present?

    self.max_hit_points = full_hit_points
  end

  def apply_hit_points_override
    self.max_hit_points = max_hit_points_input.to_i
  end

  def full_hit_points
    hit_points_at_level_one + (level - 1) * (hit_die_value + constitution_modifier)
  end

  def hit_points_at_level_one
    hit_die_value + constitution_modifier
  end

  def hit_die_value
    hit_die.to_s.delete("d").to_i
  end

  def weapon_attack_bonus(weapon)
    weapon.attack_bonus + modifier_bonus("attack_bonus")
  end

  # The sheet holds the dice; the ability modifier and the features' damage bonus come on top.
  def weapon_damage_roll(weapon)
    modifier = (weapon.ranged_weapon? ? dexterity_modifier : strength_modifier) + modifier_bonus("damage_bonus")
    "#{weapon.damage_dice} #{modifier.negative? ? "-" : "+"} #{modifier.abs}"
  end

  def armor_class
    combatant.armor_class + modifier_bonus("armor_class")
  end

  def critical_hit_threshold
    thresholds = passive_effect_payloads(trigger: "always")
      .select { |payload| payload["kind"] == "modifier" && payload["modifier"] == "critical_hit_threshold" }
      .map { |payload| payload["value"].to_i }
      .select { |value| value.between?(1, 20) }

    thresholds.min || 20
  end

  # Cached: every attack asks for them (attack and damage bonuses, AC, critical threshold).
  def passive_effect_payloads(trigger:)
    cached(:"passive_effect_payloads_#{trigger}", choices_key) do
      feature_unlocks.filter_map do |unlock|
        feature = unlock.class_feature
        payload = feature.effect_payload_at(level)
        next unless payload && payload["trigger"] == trigger

        payload.merge("feature_slug" => feature.slug, "feature_name" => feature.name).freeze
      end.freeze
    end
  end

  # In a fixed order: the simulator's random picks follow it.
  def feature_unlocks
    cached(:feature_unlocks, choices_key) do
      ClassFeature.where(player_class_id:).eager_load(:class_feature_unlocks).order("class_feature_unlocks.id")
        .select { |feature| ClassFeature.visible_for?(feature, martial_archetype:, fighting_style:) }
        .filter_map { |feature| feature.class_feature_unlocks.select { |unlock| unlock.level <= level }.presence }
        .sort_by { |unlocks| unlocks.first.id }
        .map { |unlocks| unlocks.max_by(&:level) }
    end
  end

  def action_payload(feature)
    cached(:action_payloads, choices_key) do
      feature_unlocks.to_h { |unlock| [ unlock.class_feature_id, unlock.class_feature.action_payload_at(level).freeze ] }
    end[feature.id]
  end

  def effect_payloads
    cached(:effect_payloads, choices_key) do
      feature_unlocks.to_h { |unlock| [ unlock.class_feature_id, unlock.class_feature.effect_payload_at(level).freeze ] }.freeze
    end
  end

  def combat_superiority
    cached(:combat_superiority, choices_key) do
      feature_unlocks.map(&:class_feature).find { |feature| effect_payloads[feature.id]&.dig("kind") == "resource_pool" }
    end
  end

  def class_progression
    cached(:class_progression, [ player_class_id, level ]) { player_class.progression_at(level) }
  end

  def proficiency_bonus
    class_progression&.proficiency_bonus || 2
  end

  def attacks_per_action
    class_progression&.attacks_per_action || 1
  end

  def attack_options
    weapons.map { |weapon| Combat::ActionOption.new(type: :attack, weapons: [ weapon ]) }
  end

  # Only a monster's Blood Frenzy so far.
  def advantage_on_wounded? = false

  def spellcasting_feature
    cached(:spellcasting_feature, [ player_class_id, martial_archetype_id, fighting_style_id ]) do
      feature = player_class.class_features.find_by(grants_spellcasting: true)
      feature if feature && ClassFeature.visible_for?(feature, martial_archetype: martial_archetype, fighting_style: fighting_style)
    end
  end

  def reload(*)
    @lookup_cache = nil
    super
  end

  def spellcasting_ability
    spellcasting_feature&.spellcasting_ability || spellcasting_modifier
  end

  def spellcasting_ability_modifier
    ability = spellcasting_ability or raise "#{name} has no spellcasting ability"

    public_send("#{ability}_modifier")
  end

  def spell_save_dc
    8 + proficiency_bonus + spellcasting_ability_modifier
  end

  def spell_attack_bonus
    proficiency_bonus + spellcasting_ability_modifier
  end

  # A new Hash on every call: Combat::Participant spends its own.
  def spell_slots
    feature = spellcasting_feature
    return {} unless feature

    progression = feature.spell_slot_progressions.where("level <= ?", level).order(level: :desc).first
    progression ? progression.slots_by_level : {}
  end

  def gambit_actions
    known_maneuver_ids = known_maneuvers.ids
    features = feature_unlocks.map(&:class_feature)
      .reject { |feature| feature.maneuver_of?(combat_superiority) && !known_maneuver_ids.include?(feature.id) }
      .sort_by { |feature| [ feature.class_feature_unlocks.map(&:level).min, feature.name ] }

    [ Gambit.new(action_kind: :attack), *(weapons.map { |weapon| Gambit.new(action_kind: :attack, weapon:) } if weapons.many?) ] +
      features.map { |feature| Gambit.new(action_kind: :class_feature, class_feature: feature) }
              .select { |gambit| gambit.action_surge? || gambit.class_feature.action_payload_at(level) } +
      spells.select { |spell| spell.effect_payload.present? }.sort_by { |spell| [ spell.level, spell.name ] }.map { |spell| Gambit.new(action_kind: :spell, spell:) }
  end

  private

    def has_a_weapon
      errors.add(:base, "O personagem precisa de ao menos uma arma") if combatant.nil? || combatant.weapons.reject(&:marked_for_destruction?).empty?
    end

    def choices_key
      [ player_class_id, level, martial_archetype_id, fighting_style_id ]
    end

    def cached(name, key)
      entry = (@lookup_cache ||= {})[name]
      return entry.last if entry&.first == key

      yield.tap { |value| @lookup_cache[name] = [ key, value ] }
    end

    def modifier_bonus(name)
      passive_effect_payloads(trigger: "always")
        .select { |payload| payload["kind"] == "modifier" && payload["modifier"] == name }
        .sum { |payload| payload["value"].to_i }
    end

    def martial_archetype_matches_player_class
      return unless martial_archetype

      errors.add(:martial_archetype, "must be a subclass-type class feature") unless martial_archetype.feature_type_subclass?

      if martial_archetype.player_class_id != player_class_id
        errors.add(:martial_archetype, "must belong to the character's class")
      end
    end

    def fighting_style_matches_player_class
      return unless fighting_style

      errors.add(:fighting_style, "must be an optional-type class feature") unless fighting_style.feature_type_optional?

      if fighting_style.player_class_id != player_class_id
        errors.add(:fighting_style, "must belong to the character's class")
      end
    end
end
