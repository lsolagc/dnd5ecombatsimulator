require "test_helper"

class Combat::EngagementTest < ActiveSupport::TestCase
  Fighter = Struct.new(:id, :melee_reach, :hit_points) do
    def dead? = hit_points <= 0
  end

  setup do
    @paladin, @ranger = Fighter.new(1, 5, 10), Fighter.new(2, nil, 10)
    @goblin, @archer, @tarrasque = Fighter.new("9-1", 5, 10), Fighter.new("9-2", 5, 10), Fighter.new(7, 20, 10)
    order = [ @tarrasque, @archer, @paladin, @goblin, @ranger ]
    @engagement = Combat::Engagement.new(Struct.new(:initiative_order, :participants).new(order, order))
  end

  test "a melee attack closes to the weapon's reach, both ways, and a pair's distance only shrinks" do
    @engagement.approach(@paladin, @goblin, 5)
    @engagement.approach(@paladin, @goblin, 10)

    assert_equal [ 5, 5 ], [ @engagement.distance(@paladin, @goblin), @engagement.distance(@goblin, @paladin) ]
    assert @engagement.engaged?(@paladin, @goblin)
    assert @engagement.engaged?(@goblin, @paladin)
  end

  test "attacking someone out of reach is moving to them: the attacker leaves everyone else behind" do
    @engagement.approach(@goblin, @paladin, 5)
    @engagement.approach(@paladin, @archer, 5)

    assert_nil @engagement.distance(@paladin, @goblin)
    assert_not @engagement.engaged?(@goblin, @paladin)
    assert_equal [ @archer ], @engagement.engaged_with(@paladin)
  end

  test "a pair held farther than the reach is out of reach too: closing it leaves the rest" do
    @engagement.approach(@paladin, @goblin, 5)
    @engagement.approach(@tarrasque, @paladin, 20)
    assert_equal [ @goblin ], @engagement.engaged_with(@paladin), "the tarrasque moved, not the paladin"
    assert @engagement.engaged?(@tarrasque, @paladin)

    @engagement.approach(@paladin, @tarrasque, 5)

    assert_equal 5, @engagement.distance(@paladin, @tarrasque)
    assert_nil @engagement.distance(@paladin, @goblin)
  end

  test "engagement has a direction: the tail at 20 ft reaches the paladin, the paladin's sword does not reach back" do
    @engagement.approach(@tarrasque, @paladin, 20)

    assert @engagement.engaged?(@tarrasque, @paladin)
    assert_not @engagement.engaged?(@paladin, @tarrasque)
  end

  test "without a melee weapon nobody is engaged by the ranger, and at 0 HP nobody engages or is engaged" do
    @engagement.approach(@goblin, @ranger, 5)
    @engagement.approach(@archer, @paladin, 5)
    assert_equal [ true, false ], [ @engagement.engaged?(@goblin, @ranger), @engagement.engaged?(@ranger, @goblin) ]

    @archer.hit_points = 0

    assert_not @engagement.engaged?(@archer, @paladin)
    assert_not @engagement.engaged?(@paladin, @archer)
  end

  test "the snapshot lists who is engaged with whom by id, in initiative order, and leaves out the unengaged" do
    @engagement.approach(@goblin, @paladin, 5)
    @engagement.approach(@archer, @paladin, 5)
    @engagement.approach(@tarrasque, @ranger, 20)

    assert_equal({ 7 => [ 2 ], "9-2" => [ 1 ], 1 => [ "9-2", "9-1" ], "9-1" => [ 1 ] }, @engagement.snapshot)
    assert_equal [ 7, "9-2", 1, "9-1" ], @engagement.snapshot.keys
  end
end
