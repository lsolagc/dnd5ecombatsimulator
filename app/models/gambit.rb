class Gambit < ApplicationRecord
  MAX_PER_OWNER = 6

  TARGET_LABELS = { "self" => "Self", "ally" => "Aliado", "enemy" => "Inimigo" }.freeze
  COMPATIBLE_TARGETS = { "self" => %w[self], "enemy" => %w[enemy], "ally" => %w[ally self] }.freeze
  CRITERION_LABELS = {
    "any" => "Qualquer", "hp_below" => "HP abaixo de (%)", "hp_above" => "HP acima de (%)", "lowest_hp" => "Menor HP",
    "highest_hp" => "Maior HP", "marked" => "Marcado", "unmarked" => "Não marcado", "resource_at_least" => "Recurso no mínimo"
  }.freeze
  CRITERIA_WITH_VALUE = %w[hp_below hp_above resource_at_least].freeze

  belongs_to :owner, polymorphic: true
  belongs_to :class_feature, optional: true
  belongs_to :spell, optional: true
  belongs_to :monster_feature, optional: true
  belongs_to :weapon, optional: true

  # Messages are whole pt-BR sentences: the gambits screen shows them as they are (errors.map(&:message)).
  # validate: makes a tampered enum value a validation error instead of an ArgumentError.
  enum :target, { self: 0, ally: 1, enemy: 2 }, prefix: true, validate: { message: "Alvo inválido" }
  # Append new criteria with new values; never renumber (stored as integers).
  enum :criterion, { any: 0, hp_below: 1, lowest_hp: 2, hp_above: 3, highest_hp: 4, marked: 5, unmarked: 6, resource_at_least: 7 },
                    prefix: true, validate: { message: "Critério inválido" }
  enum :action_kind, { attack: 0, class_feature: 1, spell: 2, monster_feature: 3 }, prefix: :action, validate: { message: "Ação inválida" }

  validates :position, presence: true, inclusion: { in: 1..MAX_PER_OWNER, message: "A posição vai de 1 a #{MAX_PER_OWNER}" }
  validates :criterion_value, numericality: { only_integer: true, in: 1..100, message: "O valor do critério vai de 1 a 100 (%)" },
                              if: :criterion_hp_below? # 100: wounded, any HP missing
  validates :criterion_value, numericality: { only_integer: true, in: 1..99, message: "O valor do critério vai de 1 a 99 (%)" },
                              if: :criterion_hp_above?
  validates :criterion_value, numericality: { only_integer: true, in: 1..20, message: "O valor do recurso vai de 1 a 20" },
                              if: :criterion_resource_at_least?
  validates :criterion_value, absence: { message: "Este critério não usa valor" }, unless: -> { criterion.in?(CRITERIA_WITH_VALUE) }
  validate :action_matches_its_kind
  validate :target_fits_the_action
  validate :resource_criterion_has_a_resource
  validate :owner_has_room

  SNAPSHOT_ATTRIBUTES = %w[position enabled target criterion criterion_value action_kind class_feature_id spell_id monster_feature_id weapon_id].freeze

  # With the readable texts at copy time, so the log never depends on the database (a renamed feature or spell, an edited rule).
  def snapshot
    attributes.slice(*SNAPSHOT_ATTRIBUTES).merge(
      "target_label" => TARGET_LABELS[target], "criterion_label" => criterion_label, "action_label" => action_label, "label" => label
    )
  end

  def self.log_section(snapshots:)
    rules = snapshots.sort_by { |rule| rule["position"] }
    {
      mode: rules.any? { |rule| rule["enabled"] } ? "gambits" : "aleatório",
      rules: rules.map do |rule|
        { position: rule["position"], enabled: rule["enabled"], target: rule["target_label"], criterion: rule["criterion_label"],
          action: rule["action_label"], rule: rule["label"] }
      end
    }
  end

  def label
    "#{TARGET_LABELS[target]}: #{criterion_label} → #{action_label}"
  end

  def criterion_label
    case criterion
    when "any" then "qualquer"
    when "hp_below" then "HP < #{criterion_value}%"
    when "lowest_hp" then "menor HP"
    when "hp_above" then "HP > #{criterion_value}%"
    when "highest_hp" then "maior HP"
    when "marked" then "marcado"
    when "unmarked" then "não marcado"
    when "resource_at_least" then "recurso ≥ #{criterion_value}"
    end
  end

  def action_label
    case action_kind
    when "attack" then weapon ? "Ataque: #{weapon.name}" : "Ataque"
    when "class_feature" then class_feature&.name
    when "spell" then spell&.name
    when "monster_feature" then monster_feature&.name
    end
  end

  def action_choice
    action_attack? ? [ "attack", weapon_id ].compact.join(":") : "#{action_kind}:#{class_feature_id || spell_id}"
  end

  def action_target
    case action_kind
    when "attack", "monster_feature" then "enemy"
    when "class_feature" then action_surge? ? "self" : active_feature_payload&.dig("target")
    when "spell" then spell&.effect_payload&.dig("target")
    end
  end

  def action_surge?
    action_class_feature? && class_feature&.effect_payload_at(feature_level)&.dig("kind") == "extra_action"
  end

  def active_feature_payload
    class_feature&.action_payload_at(feature_level)
  end

  private

    def feature_level
      level = owner.try(:level)
      level if level && class_feature.effect_payload_at(level)
    end

    def action_matches_its_kind
      case action_kind
      when "attack"
        errors.add(:base, "Um ataque não leva feature nem magia") if class_feature_id || spell_id
        errors.add(:weapon, "Escolha uma das armas") if weapon && weapon.combatant_id != owner.try(:combatant)&.id
        errors.add(:weapon, "Com ataque múltiplo, o monstro só ataca por ele") if weapon && owner.is_a?(Monster) && owner.attack_features.any?
      when "class_feature"
        errors.add(:class_feature, "Escolha a feature da ação") if class_feature.nil?
        errors.add(:spell, "Uma ação de feature não leva magia") if spell_id
      when "spell"
        errors.add(:spell, "Escolha a magia da ação") if spell.nil?
        errors.add(:class_feature, "Uma ação de magia não leva feature") if class_feature_id
      end

      if action_monster_feature?
        errors.add(:monster_feature, "Escolha um dos ataques múltiplos do monstro") unless owner.is_a?(Monster) && owner.attack_features.include?(monster_feature)
      elsif owner.is_a?(Monster) && !action_attack?
        errors.add(:base, "A ação de um monstro é um dos ataques dele")
      end
    end

    def target_fits_the_action
      return if target.nil? || %i[base class_feature spell monster_feature weapon].any? { |attribute| errors.include?(attribute) }

      natural = action_target
      if natural.nil?
        errors.add(:base, "Esta ação não tem efeito ativo no simulador")
      elsif !COMPATIBLE_TARGETS.fetch(natural, []).include?(target)
        errors.add(:target, "O alvo não combina com a ação (ela mira #{TARGET_LABELS[natural]})")
      end
    end

    # Ataque, a monster's attacks and cantrips spend nothing, so "recurso ≥ X" has nothing to measure.
    def resource_criterion_has_a_resource
      return unless criterion_resource_at_least?

      errors.add(:criterion, "\"Recurso no mínimo\" precisa de uma ação que gaste recurso") if action_attack? || action_monster_feature? || (action_spell? && spell&.cantrip?)
    end

    def owner_has_room
      return if owner.nil?

      others = owner.gambits.to_a.reject { |gambit| gambit.equal?(self) || (persisted? && gambit.id == id) }
      errors.add(:base, "No máximo #{MAX_PER_OWNER} gambits") if others.size >= MAX_PER_OWNER
    end
end
