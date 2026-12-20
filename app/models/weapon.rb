class Weapon < ApplicationRecord
  # The dice alone (a character's sheet adds the ability modifier) or a stat block's final damage, like 1d6 + 2.
  DAMAGE_DICE = /\A[1-9]\d*d[1-9]\d*(\s*[+-]\s*\d+)?\z/

  belongs_to :combatant

  enum :attack_type, { melee_weapon: 0, ranged_weapon: 1 }, validate: { message: "Tipo de ataque inválido" }

  validates :name, :slug, presence: true
  validates :slug, uniqueness: { scope: :combatant_id }
  validates :range, numericality: { only_integer: true, greater_than: 0 }
  validates :attack_bonus, numericality: { only_integer: true }
  validates :damage_dice, format: { with: DAMAGE_DICE, message: "deve ter o formato 1d8 ou 1d6 + 2" }
  validates :damage_type, inclusion: { in: ConditionAndDamageTypeFormatValidator::EXPECTED_STRUCTURE["damage_types"] }

  before_validation { self.slug = name.to_s.parameterize if slug.blank? }

  def range_in_squares = range / 5

  def range_in_squares=(squares)
    self.range = squares.blank? ? nil : squares.to_i * 5
  end
end
