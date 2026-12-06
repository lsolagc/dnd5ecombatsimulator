# An action or trait of a Monster, in the effect vocabulary: .okf/models/monster.md
class MonsterFeature < ApplicationRecord
  include EffectPayloadValidation

  belongs_to :monster

  validates :name, :slug, :effect_payload, presence: true
  validates :slug, uniqueness: { scope: :monster_id }
  validate :attack_has_its_bonus, if: -> { effect_payload.present? }

  def weapon_attack?
    effect_payload.values_at("kind", "attack") == %w[ damage weapon ]
  end

  private

    def attack_has_its_bonus
      payload = effect_payload.deep_stringify_keys
      errors.add(:effect_payload, "is missing attack_bonus") if payload.key?("attack") && !payload.key?("attack_bonus")
    end
end
