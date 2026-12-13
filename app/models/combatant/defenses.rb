class Combatant::Defenses
  TYPES = ConditionAndDamageTypeFormatValidator::EXPECTED_STRUCTURE["damage_types"]
  FLAGS = { "I" => "immunities", "R" => "resistances", "V" => "vulnerabilities" }.freeze

  def self.of(combatant)
    new(TYPES.filter_map do |type|
      flag, _column = FLAGS.find { |_flag, column| combatant.public_send(column).dig("damage_types", type) }
      [ type, flag ] if flag
    end.to_h)
  end

  def initialize(flags = {})
    @flags = flags.to_h.to_h { |type, flag| [ type.to_s, flag ] }.freeze
    invalid = @flags.reject { |type, flag| TYPES.include?(type) && FLAGS.key?(flag) }
    raise ArgumentError, "Unknown damage type or defense: #{invalid.inspect}" if invalid.any?

    freeze
  end

  def flag(type) = @flags[type.to_s]
  def to_h = @flags
  def immune_to?(type) = flag(type) == "I"
  def resistant_to?(type) = flag(type) == "R"
  def vulnerable_to?(type) = flag(type) == "V"
  def ==(other) = other.is_a?(self.class) && to_h == other.to_h

  def apply(amount, damage_type)
    case flag(damage_type)
    when "I" then 0
    when "R" then amount / 2
    when "V" then amount * 2
    else amount
    end
  end

  def columns_for(combatant)
    FLAGS.to_h do |flag, column|
      [ column, combatant.public_send(column).merge("damage_types" => TYPES.index_with { |type| @flags[type] == flag }) ]
    end
  end
end
