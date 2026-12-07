# An action or trait of a Monster, in the effect vocabulary: .okf/models/monster.md
class MonsterFeature < ApplicationRecord
  include EffectPayloadValidation

  # A die and an optional number: "1d6", "1d6 + 2", "1d6 - 1".
  WEAPON_ROLL = /\A[1-9]\d*d[1-9]\d*(\s*[+-]\s*\d+)?\z/

  belongs_to :monster

  validates :name, :slug, :effect_payload, presence: true
  validates :slug, uniqueness: { scope: :monster_id }
  validate :attack_has_its_bonus, if: -> { effect_payload.is_a?(Hash) }
  validate :weapon_is_usable, if: :weapon_attack?
  validate :multiattack_uses_the_monsters_weapons, if: :multiattack?

  def weapon_attack?
    effect_payload.is_a?(Hash) && effect_payload.values_at("kind", "attack") == %w[ damage weapon ]
  end

  def multiattack?
    effect_payload.is_a?(Hash) && effect_payload["kind"] == "multiattack"
  end

  # The vocabulary has one advantage so far: Blood Frenzy's.
  def blood_frenzy?
    effect_payload.is_a?(Hash) && effect_payload["kind"] == "advantage"
  end

  private

    def attack_has_its_bonus
      payload = effect_payload.deep_stringify_keys
      errors.add(:effect_payload, "is missing attack_bonus") if payload.key?("attack") && !payload.key?("attack_bonus")
    end

    # .okf/models/monster.md (Features)
    def weapon_is_usable
      target, roll, save = effect_payload.values_at("target", "roll", "save")
      errors.add(:effect_payload, "target must be enemy on a weapon") unless target == "enemy"
      errors.add(:effect_payload, "roll must be a die and an optional number on a weapon, like 1d6 + 2") unless WEAPON_ROLL.match?(roll.to_s)
      errors.add(:effect_payload, "save.dc must be a number on a weapon") if save.is_a?(Hash) && !save["dc"].is_a?(Integer)
    end

    # .okf/models/monster.md (Features)
    def multiattack_uses_the_monsters_weapons
      slugs = effect_payload["attacks"]
      return unless monster && slugs.is_a?(Array)

      weapons = monster.monster_features.select(&:weapon_attack?).map(&:slug)
      errors.add(:effect_payload, "attacks must list one or more of its monster's weapons: #{weapons.join(', ')}") unless slugs.any? && (slugs - weapons).empty?
    end
end
