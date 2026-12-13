module Dice
  class D20Roll < RollResult
    def initialize(natural:, total:, modifier:, rolls: [ natural ], advantage: nil)
      super(natural:, total:, rolls:)
      @modifier = modifier
      @advantage = advantage
    end

    def with_advantage = paired_with(Dice.d20(modifier: @modifier).natural, advantage: true)

    def with_disadvantage = paired_with(Dice.d20(modifier: @modifier).natural, advantage: false)

    def reroll_lower_die
      fresh = Dice.d20(modifier: @modifier)
      return fresh if @advantage.nil?

      D20Roll.new(natural: rolls.max, total: rolls.max + @modifier, modifier: @modifier).paired_with(fresh.natural, advantage: @advantage)
    end

    protected

      def paired_with(other_natural, advantage:)
        dice = [ natural, other_natural ]
        kept = advantage ? dice.max : dice.min
        D20Roll.new(natural: kept, total: kept + @modifier, modifier: @modifier, rolls: dice, advantage:)
      end
  end
end
