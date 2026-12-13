module Combat
  class SavingThrow
    attr_reader :ability, :dc, :natural, :total, :success, :rerolls_used

    def initialize(actor:, ability:, dc:, advantage: false, disadvantage: false, rerolls: [])
      @ability = ability.to_s
      @dc = dc.to_i
      @rerolls_used = []

      roll = Dice.d20(modifier: actor.public_send("#{@ability}_modifier"))
      roll = advantage ? roll.with_advantage : roll.with_disadvantage if advantage ^ disadvantage
      rerolls.each do |reroll|
        break if roll.total >= @dc
        next unless reroll.when == "failed"

        roll = roll.reroll_lower_die
        @rerolls_used << reroll
      end

      @natural = roll.natural
      @total = roll.total
      @success = @total >= @dc
    end

    def rerolled = rerolls_used.any?
  end
end
