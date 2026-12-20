ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...

    # A monster from db/seeds/monsters/<slug>.yml, loaded on first use: seed_monster("goblin").
    def seed_monster(slug)
      path = SeedData::ROOT.join("monsters/#{slug}.yml")
      name = YAML.safe_load_file(path).fetch("name")
      Monster.find_by(name:) || SeedData.load_monster(path).then { Monster.find_by!(name:) }
    end

    # A valid monster made for the test: a Kobold, with +attributes+ over it.
    # A character needs a weapon.
    def armed(**combatant)
      { combatant_attributes: { weapons_attributes: [ { name: "Espada", damage_dice: "1d8" } ], **combatant } }
    end

    def create_monster(**attributes)
      Monster.create!(name: "Kobold", challenge_rating: 0.125, size: "small", creature_type: "humanoid", hit_dice: "2d6", **attributes)
    end

    # The Combat::Participant the character fights as: in a Combat::Encounter, or a Combat::Simulator's (after #call).
    def participant_of(source, character)
      encounter = source.is_a?(Combat::Encounter) ? source : source.encounter
      encounter.participants.find { |participant| participant.character.equal?(character) }
    end

    # A fight between the sheets in the order given (Combat::Simulator's is by combatant id), before initiative:
    # in party order, or the given order of sheets.
    def build_encounter(party_one:, party_two:, hit_points: {}, initiative_order: nil)
      party = ->(sheets) { sheets.map { |sheet| Combat::Participant.new(sheet, hit_points: hit_points[sheet.combatant.id]) } }
      encounter = Combat::Encounter.new(party_one: party.(party_one), party_two: party.(party_two))
      encounter.initiative_order = initiative_order.map { |sheet| participant_of(encounter, sheet) } if initiative_order
      encounter
    end

    # The turns of the encounter as Combat::Simulator plays them: rng is a simulator's for that seed, the rules
    # the actors' own gambits (or the copy).
    def build_turn_executor(encounter, rng: Random.new(1), gambits: nil)
      Combat::TurnExecutor.new(encounter:, rng:, policy: Combat::GambitPolicy.new(encounter:, rng:, gambits:))
    end
  end
end
