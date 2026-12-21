module Combat
  class Engagement
    EMPTY = {}.freeze

    def initialize(encounter)
      @encounter = encounter
      @near = {}.compare_by_identity
    end

    def approach(actor, target, feet)
      held = near(actor)[target]
      return if held && held <= feet

      @snapshot = nil
      leave(actor)
      (@near[actor] ||= {}.compare_by_identity)[target] = feet
      (@near[target] ||= {}.compare_by_identity)[actor] = feet
    end

    def distance(one, other) = near(one)[other]

    def engaged?(actor, target)
      feet = near(actor)[target]
      !feet.nil? && !actor.dead? && !target.dead? && actor.melee_reach.to_i >= feet
    end

    def engaged_with(actor) = by_initiative(near(actor).filter_map { |target, _feet| target if engaged?(actor, target) })

    # Logged after every action, but it only changes on an approach or when someone with a pair falls (nobody gets up from 0 HP).
    def snapshot
      fallen = @near.each_key.count(&:dead?)
      return @snapshot if @snapshot && @fallen == fallen

      @fallen = fallen
      @snapshot = by_initiative(@near.keys).each_with_object({}) do |participant, engaged|
        list = engaged_with(participant)
        engaged[participant.id] = list.map(&:id).freeze if list.any?
      end.freeze
    end

    private

      def near(participant) = @near.fetch(participant, EMPTY)

      def leave(actor)
        @near.delete(actor)&.each_key { @near[it].delete(actor) }
      end

      def by_initiative(participants)
        return participants unless participants.many?

        @position ||= @encounter.initiative_order.each_with_index.to_h.compare_by_identity
        participants.sort_by { @position[it] }
      end
  end
end
