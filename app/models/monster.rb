# A creature from an SRD stat block, the second kind of Combatant: .okf/models/monster.md
class Monster < ApplicationRecord
  include AbilityScores
  include CombatantBehavior
  include GambitOwner

  CHALLENGE_RATINGS = [ 0, 0.125, 0.25, 0.5, *1..30 ].freeze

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

  before_create :initialize_combatant, if: -> { combatant.nil? }

  def initialize_combatant
    self.combatant = Combatant.new(combatable: self)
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
end
