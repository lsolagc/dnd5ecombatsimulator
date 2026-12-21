module Combat
  class Encounter
    attr_reader :party_one, :party_two, :participants
    attr_accessor :initiative_order

    def initialize(party_one:, party_two:)
      @party_one = party_one
      @party_two = party_two
      @participants = party_one + party_two
      @initiative_order = @participants
    end

    def engagement = @engagement ||= Engagement.new(self)

    def party_for(participant)
      party_one.include?(participant) ? :party_one : :party_two
    end

    def allies_of(participant)
      party_for(participant) == :party_one ? party_one : party_two
    end

    def enemies_of(participant)
      party_for(participant) == :party_one ? party_two : party_one
    end

    def alive(party)
      party.reject(&:dead?)
    end

    def first_living_enemy(participant)
      enemies = enemies_of(participant)
      initiative_order.find { |candidate| enemies.include?(candidate) && !candidate.dead? }
    end

    def over?
      alive(party_one).empty? || alive(party_two).empty?
    end

    def start_turn(actor)
      participants.each do |participant|
        participant.expire_statuses!(source: actor, ends: "source_turn_start")
        participant.shorten_statuses!(source: actor)
      end
    end

    def end_turn(actor)
      participants.each { |participant| participant.expire_statuses!(source: actor, ends: "source_turn_end") }
    end
  end
end
