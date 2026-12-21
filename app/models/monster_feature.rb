class MonsterFeature < ApplicationRecord
  include EffectPayloadValidation

  belongs_to :monster

  validates :name, :slug, :effect_payload, presence: true
  validates :slug, uniqueness: { scope: :monster_id }
  validate :attack_has_its_bonus, if: -> { effect_payload.is_a?(Hash) }
  validate :multiattack_uses_the_monsters_weapons, if: :multiattack?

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

    def multiattack_uses_the_monsters_weapons
      slugs = effect_payload["attacks"]
      return unless monster && slugs.is_a?(Array)

      weapons = monster.weapons.map(&:slug)
      errors.add(:effect_payload, "attacks must list one or more of its monster's weapons: #{weapons.join(', ')}") unless slugs.any? && (slugs - weapons).empty?
    end
end
