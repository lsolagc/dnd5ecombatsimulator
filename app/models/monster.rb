# A creature from an SRD stat block, the second kind of Combatant: .okf/models/monster.md
class Monster < ApplicationRecord
  include AbilityScores
  include CombatantBehavior

  CHALLENGE_RATINGS = [ 0, 0.125, 0.25, 0.5, *1..30 ].freeze

  enum :size, %i[ tiny small medium large huge gargantuan ], validate: true
  enum :creature_type, %i[ aberration beast celestial construct dragon elemental fey fiend giant humanoid monstrosity ooze plant undead ], validate: true

  has_one :combatant, as: :combatable
  behave_as_combatant
  delegate_ability_scores_to :combatant
  accepts_nested_attributes_for :combatant

  # In a fixed order: the simulator's random picks will follow it.
  has_many :monster_features, -> { order(:id) }, dependent: :destroy

  validates :name, presence: true, uniqueness: true
  # numericality reads the raw value: the decimal cast would turn "1/4" into 1 and "abc" into 0, both in the list.
  validates :challenge_rating, numericality: true, inclusion: { in: CHALLENGE_RATINGS }

  before_create :initialize_combatant, if: -> { combatant.nil? }

  def initialize_combatant
    self.combatant = Combatant.new(combatable: self)
  end
end
