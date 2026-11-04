# An action or trait of a Monster, in the effect vocabulary: .okf/models/monster.md
class MonsterFeature < ApplicationRecord
  include EffectPayloadValidation

  belongs_to :monster

  validates :name, :slug, :effect_payload, presence: true
  validates :slug, uniqueness: { scope: :monster_id }
end
