module Combat
  class Status < Data.define(:kind, :source, :ends)
    KINDS = %w[next_attack_advantage disadvantage_on_next_save].freeze
    ENDS = %w[source_turn_start source_next_turn_end source_turn_end].freeze

    def initialize(kind:, source:, ends: nil)
      raise ArgumentError, "Unsupported status kind: #{kind.inspect}" unless KINDS.include?(kind)
      raise ArgumentError, "Unsupported status end: #{ends.inspect}" unless ends.nil? || ENDS.include?(ends)

      super
    end
  end
end
