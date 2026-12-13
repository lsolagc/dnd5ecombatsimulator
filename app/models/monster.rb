# A creature from an SRD stat block, the second kind of Combatant: .okf/models/monster.md
class Monster < ApplicationRecord
  include AbilityScores
  include CombatantBehavior
  include GambitOwner

  CHALLENGE_RATINGS = [ 0, 0.125, 0.25, 0.5, *1..30 ].freeze
  HIT_DICE_FORMAT = /\A[1-9]\d*d[1-9]\d*\z/

  enum :size, %i[ tiny small medium large huge gargantuan ], validate: true
  enum :creature_type, %i[ aberration beast celestial construct dragon elemental fey fiend giant humanoid monstrosity ooze plant undead ], validate: true

  has_one :combatant, as: :combatable
  behave_as_combatant
  delegate_ability_scores_to :combatant
  accepts_nested_attributes_for :combatant
  delegate :proficiency_bonus, to: :combatant

  # In a fixed order: the simulator's random picks follow it.
  has_many :monster_features, -> { order(:id) }, dependent: :destroy

  validates :name, presence: true, uniqueness: true
  # numericality reads the raw value: the decimal cast would turn "1/4" into 1 and "abc" into 0, both in the list.
  validates :challenge_rating, numericality: true, inclusion: { in: CHALLENGE_RATINGS }
  # Only the dice ("2d6"): the bonus is the CON modifier per die, as in every SRD stat block.
  validates :hit_dice, format: { with: HIT_DICE_FORMAT }

  before_create :initialize_combatant, if: -> { combatant.nil? }

  def initialize_combatant
    self.combatant = Combatant.new(combatable: self)
  end

  # What its hit dice can roll, "2d6" with CON 10 2..12; never below 1.
  def hit_points_range
    count, faces = hit_dice_terms
    bonus = constitution_modifier * count
    [ count + bonus, 1 ].max..[ count * faces + bonus, 1 ].max
  end

  # A maximum rolled on +rng+ (one rand per die), within hit_points_range.
  def roll_max_hit_points(rng)
    count, faces = hit_dice_terms
    [ Array.new(count) { rng.rand(1..faces) }.sum + constitution_modifier * count, 1 ].max
  end

  # What a fight reads of its sheet (Combat::Participant, Combat::FeatureBook): .okf/models/monster.md (In combat)
  def level = 1
  def attacks_per_action = 1
  def critical_hit_threshold = 20
  def spellcasting_feature = nil
  def spells = []
  def spell_slots = {}
  def feature_unlocks = []
  def effect_payloads = {}
  def passive_effect_payloads(trigger:) = []
  def advantage_on_wounded? = monster_features.any?(&:blood_frenzy?)

  # What it can attack with, and so name in a gambit: its multiattacks, else its weapons, in monster_features' order.
  def attack_features
    monster_features.select(&:multiattack?).presence || monster_features.select(&:weapon_attack?)
  end

  # One per attack_features; a multiattack of a weapon it lost raises KeyError.
  def attack_options
    weapons = monster_features.select(&:weapon_attack?).index_by(&:slug)
    attack_features.map do |feature|
      attacks = feature.multiattack? ? weapons.fetch_values(*feature.effect_payload["attacks"]) : [ feature ]
      Combat::ActionOption.new(type: :attack, weapons: attacks, monster_feature: feature)
    end
  end

  private

    def hit_dice_terms = hit_dice.split("d").map(&:to_i)
end
