require "test_helper"
require "minitest/mock"

# Safety net for refactoring Combat::Simulator (.okf/ops/combat-regression.md): every composition of
# CombatRegression, on every seed, must replay its golden file byte for byte and stay under its query
# ceiling. COMBAT_REGRESSION_WRITE=1 (bin/rails combat_regression:regenerate) rewrites both instead.
class CombatRegressionTest < ActiveSupport::TestCase
  WRITE = ENV["COMBAT_REGRESSION_WRITE"] == "1"

  setup { CombatRegression.load_seeds! }

  test "every seeded simulation replays its golden file and the set covers the mechanics it guards" do
    eldritch_saves = 0
    run = Combat::ActionRunner.method(:call)
    spy = ->(**options) { eldritch_saves += 1 if options[:disadvantage_on_save]; run.(**options) }

    results = Combat::ActionRunner.stub(:call, spy) do
      CombatRegression::COMPOSITIONS.flat_map do |name, composition|
        each_composition_seed(name, composition) do |seeded|
          yaml = YAML.dump(seeded)
          path = CombatRegression.golden_path(name)
          WRITE ? File.write(path, yaml) : assert_equal(File.read(path), yaml, "#{name}: the simulation changed")
          seeded.values
        end
      end
    end

    assert_operator results.size, :>=, 60
    assert_empty missing_coverage(results, eldritch_saves:), "the regression set no longer exercises these"
  end

  # The spells, unlocks, monster features and weapons are read in a fixed order (PlayerCharacter#spells, #feature_unlocks, Monster#monster_features, Combatant#weapons), not
  # in the tables' physical order: reversed here (near enough: each UPDATE writes a new row version), the seeds still replay.
  test "a seed replays the same whatever the physical order of the spells, unlocks, monster features and weapons" do
    skip "write mode" if WRITE

    tables = %w[spells player_character_spells class_features class_feature_unlocks monster_features weapons]
    tables.each { |table| reverse_physical_order!(table) }

    CombatRegression::COMPOSITIONS.each do |name, composition|
      each_composition_seed(name, composition) do |seeded|
        assert_equal File.read(CombatRegression.golden_path(name)), YAML.dump(seeded), "#{name}: the simulation changed with the table order"
      end
    end
  end

  # The simulator runs these by the kind of their effect (ClassFeatureUnlock::EFFECT_KINDS), never by name:
  # renamed, every seed replays its golden file once the new names are read back as the old ones.
  RENAMED = {
    "action-surge" => [ "Action Surge", "Surto de Ação" ],
    "battle-master-combat-superiority" => [ "Combat Superiority", "Superioridade em Combate" ],
    "eldritch-knight-war-magic" => [ "War Magic", "Magia de Guerra" ],
    "eldritch-knight-improved-war-magic" => [ "Improved War Magic", "Magia de Guerra Aprimorada" ],
    "eldritch-knight-eldritch-strike" => [ "Eldritch Strike", "Golpe Místico" ],
    "indomitable" => [ "Indomitable", "Indomável" ]
  }.freeze

  test "a seed replays the same with the features the simulator runs by kind renamed" do
    skip "write mode" if WRITE

    RENAMED.each { |slug, (_, renamed)| assert_operator ClassFeature.where(slug:).update_all(name: renamed), :>=, 1, slug }

    CombatRegression::COMPOSITIONS.each do |name, composition|
      each_composition_seed(name, composition) do |seeded|
        yaml = RENAMED.values.sort_by { |_, renamed| -renamed.size }.reduce(YAML.dump(seeded)) { |dump, (original, renamed)| dump.gsub(renamed, original) }
        assert_equal File.read(CombatRegression.golden_path(name)), yaml, "#{name}: the simulation changed with the features renamed"
      end
    end
  end

  test "no composition goes over its query ceiling per simulation" do
    counts = CombatRegression::COMPOSITIONS.to_h do |name, composition|
      [ name, CombatRegression.within(composition) { CombatRegression.queries_per_sim(composition) } ]
    end
    return File.write(CombatRegression.query_baseline_path, YAML.dump(counts)) if WRITE

    YAML.load_file(CombatRegression.query_baseline_path).each do |name, baseline|
      assert_operator counts.fetch(name), :<=, baseline * 1.1, "#{name}: queries per simulation went over the baseline + 10%"
    end
  end

  private

    def each_composition_seed(name, composition)
      CombatRegression.within(composition) do
        yield CombatRegression::SEEDS.to_h { |seed| [ seed, CombatRegression.normalize(CombatRegression.simulate(composition, seed, &:call)) ] }
      end
    end

    def reverse_physical_order!(table)
      connection = ActiveRecord::Base.connection
      ids = connection.select_values("SELECT id FROM #{table} ORDER BY id")
      ids.reverse_each { |id| connection.execute("UPDATE #{table} SET id = id WHERE id = #{Integer(id)}") }
      assert_not_equal ids, connection.select_values("SELECT id FROM #{table} ORDER BY ctid"), "#{table}: the physical order did not change"
    end

    def missing_coverage(results, eldritch_saves:)
      entries = results.flat_map { |result| result[:round_log].flat_map { |round| round[:turns] } }
      attacks = entries.flat_map { |entry| entry[:results] }.select { |effect| effect[:kind] == :attack }
      monsters = Monster.pluck(:name)
      by_monster, by_character = entries.partition { |entry| monsters.include?(entry[:actor_name].sub(/ \d+\z/, "")) }
        .map { |side| side.flat_map { |entry| entry[:results] }.select { |effect| effect[:kind] == :attack } }
      type = ->(entry) { entry.dig(:action, :type) }
      # Damage as rolled (the effect's amount, an attack's too, before defenses) against the HP it took.
      damage = entries.flat_map { |entry| entry[:results].flat_map { |effect| [ effect, *effect[:riders] ] } }
        .filter_map { |effect| [ effect[:amount], effect[:hp_before] - effect[:hp_after], effect[:hp_after] ] if effect[:kind].in?(%i[attack damage]) }
        .select { |rolled, _taken, hp_after| rolled.to_i.positive? && hp_after.positive? }
      maneuver_rider = ->(attack) { attack[:riders].any? { |rider| rider[:kind] } }
      {
        "critical hit" => attacks.any? { |attack| attack.dig(:attack_roll, :hit) && attack.dig(:attack_roll, :crit) },
        "maneuver rider" => attacks.any?(&maneuver_rider),
        "maneuver rider on a critical hit" => attacks.any? { |attack| maneuver_rider.(attack) && attack.dig(:attack_roll, :crit) },
        "advantage from Distracting Strike" => by_character.any? { |attack| attack[:advantage] },
        "cast_spell turn" => entries.any? { |entry| type.(entry) == :cast_spell },
        "War Magic bonus attack" => entries.any? { |entry| entry[:bonus] },
        "random Action Surge" => entries.any? { |entry| entry[:extra] && entry[:gambit] == Combat::TurnExecutor::RANDOM_GAMBIT },
        "Action Surge by gambit" => entries.any? { |entry| type.(entry) == :action_surge },
        "Second Wind heal" => entries.any? { |entry| entry.dig(:action, :feature_slug) == "second-wind" && entry[:results].any? { |effect| effect[:kind] == :heal } },
        "entry driven by a gambit" => entries.any? { |entry| entry[:gambit].is_a?(Hash) && entry[:gambit].keys == %i[position rule] },
        "idle entry" => entries.any? { |entry| type.(entry) == :idle },
        "victory" => results.any? { |result| result[:outcome] == :victory },
        "max_rounds_reached" => results.any? { |result| result[:outcome] == :max_rounds_reached },
        "Eldritch Strike disadvantage on a save" => eldritch_saves.positive?,
        "Eldritch Strike rider on a hit" => attacks.any? { |attack| attack.dig(:attack_roll, :hit) && attack[:riders].any? { |rider| rider[:statuses] == [ "disadvantage_on_next_save" ] } },
        "goblin's scimitar" => attacks.any? { |attack| attack[:weapon_slug] == "scimitar" },
        "goblin's shortbow" => attacks.any? { |attack| attack[:weapon_slug] == "shortbow" },
        "sahuagin's multiattack" => entries.any? { |entry| entry[:results].pluck(:weapon_slug) == %w[bite spear] },
        "sahuagin's Blood Frenzy" => by_monster.any? { |attack| attack[:advantage] },
        "a monster's gambit at the wounded" => entries.any? { |entry| entry[:actor_name] == "Sahuagin" && entry[:gambit].is_a?(Hash) && entry[:gambit][:rule].include?("HP < 100%") },
        "hit by a monster's weapon" => by_monster.any? { |attack| attack.dig(:attack_roll, :hit) },
        "damage halved by a resistance" => damage.any? { |rolled, taken, _| rolled >= 2 && taken == rolled / 2 },
        "damage blocked by an immunity" => damage.any? { |_, taken, _| taken.zero? },
        "damage doubled by a vulnerability" => damage.any? { |rolled, taken, _| taken == rolled * 2 }
      }.reject { |_, covered| covered }.keys
    end
end
