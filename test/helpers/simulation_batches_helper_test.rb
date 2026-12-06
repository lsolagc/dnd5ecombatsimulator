require "test_helper"

class SimulationBatchesHelperTest < ActionView::TestCase
  test "the challenge rating reads as a fraction, or a whole number" do
    { 0 => "CR 0", 0.125 => "CR 1/8", 0.25 => "CR 1/4", 0.5 => "CR 1/2", 1 => "CR 1", 30 => "CR 30" }.each do |rating, label|
      assert_equal label, challenge_rating_label(Monster.new(challenge_rating: rating))
    end
  end
end
