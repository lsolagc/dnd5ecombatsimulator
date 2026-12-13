require "test_helper"

class SimulationBatchesControllerTest < ActionDispatch::IntegrationTest
  test "new offers every character to both sides" do
    get new_simulation_batch_url

    assert_response :success
    assert_select "h2", text: "Lado A"
    assert_select "h2", text: "Lado B"
    assert_select "select[data-side=party_one] option[value='#{player_characters(:aragorn).combatant.id}']"
    assert_select "template[data-combatant-id='#{player_characters(:aragorn).combatant.id}'] input[name='simulation_batch[combatants][#{player_characters(:aragorn).combatant.id}][armor_class]'][value='16']"
  end

  test "new summarizes each combatant's enabled gambits, or random action without any" do
    aragorn, merlin = player_characters(:aragorn), player_characters(:merlin)
    Gambit.create!(owner: aragorn, position: 1, target: :enemy, criterion: :lowest_hp, action_kind: :attack)
    Gambit.create!(owner: aragorn, position: 2, target: :enemy, criterion: :any, action_kind: :attack, enabled: false)

    get new_simulation_batch_url

    assert_select "template[data-combatant-id='#{aragorn.combatant.id}'] .sim-card__gambits" do
      assert_select ".sim-card__gambits-rules", text: "1. Inimigo: menor HP → Ataque"
      assert_select "a[href='#{player_character_gambits_path(aragorn)}']", text: "Editar gambits"
    end
    assert_select "template[data-combatant-id='#{merlin.combatant.id}'] .sim-card__gambits-rules", text: "Ação aleatória"
  end

  test "show lists each combatant's gambits from the batch's copy" do
    aragorn, merlin = player_characters(:aragorn), player_characters(:merlin)
    Gambit.create!(owner: aragorn, position: 1, target: :enemy, criterion: :lowest_hp, action_kind: :attack)
    Gambit.create!(owner: aragorn, position: 2, target: :enemy, criterion: :any, action_kind: :attack, enabled: false)
    batch = SimulationBatch.create!(requested_count: 1, combatants: { aragorn.combatant.id => combatant_params("party_one"), merlin.combatant.id => combatant_params("party_two") })
    aragorn.gambits.destroy_all

    get simulation_batch_url(batch)

    assert_select ".sim-side--party_one details.sim-roster__gambits[open]" do
      assert_select "summary", text: "Gambits · 1 de 2 ligadas"
      assert_select "li", text: "1Inimigo: menor HP → Ataque"
      assert_select "li.is-off", text: "2Inimigo: qualquer → Ataque (desligado)"
    end
    assert_select ".sim-side--party_two .sim-roster__gambits", text: "Gambits · Aleatório"
  end

  test "create starts the experiment with the edited parameters" do
    aragorn, elora, merlin = player_characters(:aragorn), player_characters(:elora), player_characters(:merlin)

    assert_enqueued_jobs 20, only: SimulationRunJob do
      post simulation_batches_url, params: { simulation_batch: { requested_count: 20, combatants: {
        aragorn.combatant.id => combatant_params("party_one", armor_class: 19),
        elora.combatant.id => combatant_params("party_one"),
        merlin.combatant.id => combatant_params("party_two", defenses: { fire: "R" })
      } } }
    end

    batch = SimulationBatch.last
    assert_redirected_to simulation_batch_url(batch)
    assert_equal [ aragorn.combatant.id, elora.combatant.id ].sort, batch.party_one_ids.sort
    assert_equal 19, batch.combatant_settings[aragorn.combatant.id.to_s]["armor_class"]
    assert_equal({ "fire" => "R" }, batch.combatant_settings[merlin.combatant.id.to_s]["defenses"])
  end

  test "create refuses a combat with only one side and keeps the chosen cards" do
    aragorn = player_characters(:aragorn)

    assert_no_enqueued_jobs do
      post simulation_batches_url, params: { simulation_batch: { requested_count: 5, combatants: { aragorn.combatant.id => combatant_params("party_one", armor_class: 19) } } }
    end

    assert_response :unprocessable_entity
    assert_select "#error_explanation", text: /Cada lado do combate precisa de pelo menos um combatente/
    assert_select ".sim-side--party_one .sim-card input[name$='[armor_class]'][value='19']"
  end

  test "new from a finished experiment pre-fills its combatants and parameters" do
    aragorn, merlin = player_characters(:aragorn), player_characters(:merlin)
    batch = SimulationBatch.create!(requested_count: 40, combatants: {
      aragorn.combatant.id => combatant_params("party_one", armor_class: 21), merlin.combatant.id => combatant_params("party_two")
    })

    get new_simulation_batch_url(from: batch.id)

    assert_select ".sim-side--party_one .sim-card[data-combatant-id='#{aragorn.combatant.id}'] input[name$='[armor_class]'][value='21']"
    assert_select ".sim-side--party_one .sim-card .sim-field.is-edited[data-field=armor_class]"
    assert_select ".sim-side--party_two .sim-card[data-combatant-id='#{merlin.combatant.id}']"
    assert_select "input[name='simulation_batch[requested_count]'][value='40']"
  end

  test "cancel stops a running batch" do
    batch = SimulationBatch.create!(party_one_ids: [ player_characters(:aragorn).combatant.id ], party_two_ids: [ player_characters(:merlin).combatant.id ], requested_count: 5, status: "running")

    post cancel_simulation_batch_url(batch)

    assert batch.reload.cancelled?
    assert_redirected_to simulation_batch_url(batch)
  end

  test "logs downloads one JSON file with the header and every simulation, each with its seed" do
    batch = SimulationBatch.create!(party_one_ids: [ player_characters(:aragorn).combatant.id ], party_two_ids: [ player_characters(:merlin).combatant.id ], requested_count: 2)
    2.times { SimulationRunJob.perform_now(batch) }

    get logs_simulation_batch_url(batch)

    assert_response :success
    assert_equal "application/json", response.media_type
    assert_includes response.headers["Content-Disposition"], %(filename="simulacoes-batch-#{batch.id}.json")
    log = JSON.parse(response.body)
    assert_equal %w[ header simulations ], log.keys
    assert_equal batch.simulation_runs.map(&:seed), log["simulations"].pluck("seed")
    assert log["simulations"].first.key?("round_log")
  end

  test "show summarizes a finished batch" do
    batch = SimulationBatch.create!(party_one_ids: [ player_characters(:aragorn).combatant.id ], party_two_ids: [ player_characters(:merlin).combatant.id ], requested_count: 3, status: "completed")
    [ [ "party_one", 10, 4, 7 ], [ "party_one", 5, 0, 12 ], [ nil, 0, 0, 3 ] ].each do |winner, done, wasted, damage|
      batch.simulation_runs.create!(seed: 1, elapsed_ms: 10, outcome: winner ? "victory" : "draw", winning_party: winner, result: {},
                                    healing_done: done, healing_wasted: wasted, max_round_damage: damage)
    end

    get simulation_batch_url(batch)

    assert_select "#batch_summary .sim-headline", text: /Lado A venceu 66,7% dos combates/
    { "Vitórias do lado A" => "66,7%", "Vitórias do lado B" => "0,0%", "Sem vencedor" => "33,3%" }.each do |label, value|
      assert_select "#batch_summary .sim-legend__item", text: /#{label}\s+#{Regexp.escape(value)}\s/
    end
    { "Cura realizada" => "15", "Cura desperdiçada" => "4", "Maior dano em um round" => "12" }.each do |label, value|
      assert_select ".sim-tile", text: /#{label}\s+#{value}\s/
    end
  end

  test "new offers the characters and the monsters apart, a monster by its CR as a fraction" do
    goblin = create_goblin
    Monster.create!(name: "Ogro", challenge_rating: 2, size: "large", creature_type: "giant", hit_dice: "7d10")

    get new_simulation_batch_url

    %w[ party_one party_two ].each do |side|
      assert_select "select[data-side=#{side}] optgroup[label=Personagens] option", text: "Aragorn — #{player_characters(:aragorn).player_class.name}, nível 1"
      assert_select "select[data-side=#{side}] optgroup[label=Monstros] option", count: 2
      assert_select "select[data-side=#{side}] optgroup[label=Monstros] option[value='#{goblin.combatant.id}']", text: "Goblin — CR 1/4"
      assert_select "select[data-side=#{side}] optgroup[label=Monstros] option", text: "Ogro — CR 2"
    end
    assert_select "template[data-combatant-id='#{goblin.combatant.id}']" do
      assert_select ".sim-card__meta", text: "Monstro · CR 1/4 · HP máx. 7"
      assert_select "input[name$='[quantity]'][value='1'][min='1'][max='20']:not([data-blueprint])"
      assert_select "input[name$='[current_hit_points]'][value='7'][max='7']"
      assert_select "input[name$='[armor_class]'][value='15']"
      assert_select ".sim-card__weapons", text: /Armas\s+Cimitarra \+4, 1d6 \+ 2 cortante · Arco Curto \+4, 1d6 \+ 2 perfurante/
      assert_select ".sim-card__gambits", text: /\AGambits\s+Ação aleatória\z/
      assert_select "[name$='[attack_bonus]'], [name$='[damage_dice]'], [name$='[damage_type]'], a", count: 0
    end
    assert_select "template[data-combatant-id='#{player_characters(:aragorn).combatant.id}'] input[name$='[quantity]']", count: 0
  end

  test "a card with multiattacks shows them, not the weapons alone, and its rules, read-only" do
    SeedData.load_monster(SeedData::ROOT.join("monsters/sahuagin.yml"))

    get new_simulation_batch_url

    assert_select "template[data-combatant-id='#{Monster.find_by!(name: "Sahuagin").combatant.id}']" do
      assert_select ".sim-card__weapons" do |weapons|
        assert_equal "Ataque múltiplo: Mordida +3, 1d4 + 1 perfurante + Lança +3, 1d8 + 1 perfurante · Mordida +3, 1d4 + 1 perfurante + Garras +3, 1d4 + 1 cortante", weapons.text.squish
      end
      assert_select ".sim-card__gambits" do |gambits|
        assert_equal "Gambits 1. Inimigo: HP < 100% → Mordida + Lança · 2. Inimigo: qualquer → Mordida + Lança", gambits.text.squish
      end
      assert_select "a", count: 0
    end
  end

  test "new queries the same with more monsters" do
    rule = ->(monster) { monster.add_gambit(target: :enemy, criterion: :any, action_kind: :monster_feature, monster_feature: monster.monster_features.first).persisted? or flunk }
    rule.(create_goblin)
    count = -> { CombatRegression.count_queries { get new_simulation_batch_url } }
    count.call # warm up
    before = count.call
    3.times do |n|
      ogre = Monster.create!(name: "Ogro #{n}", challenge_rating: 2, size: "large", creature_type: "giant", hit_dice: "7d10")
      ogre.monster_features.create!(name: "Clava", slug: "club", effect_payload: { kind: "damage", attack: "weapon", attack_bonus: 6, roll: "2d8 + 4", damage_type: "bludgeoning", target: "enemy" })
      rule.(ogre)
    end

    assert_equal before, count.call
  end

  test "create refuses a monster's invalid quantity or HP and keeps what was typed" do
    goblin = create_goblin
    entry = { side: "party_two", quantity: 4, current_hit_points: 7, armor_class: 15 }

    [ [ :quantity, "0" ], [ :quantity, "21" ], [ :quantity, "" ], [ :quantity, "abc" ], [ :quantity, "1.5" ], [ :current_hit_points, "0" ], [ :current_hit_points, "8" ] ].each do |key, typed|
      assert_no_enqueued_jobs do
        post simulation_batches_url, params: { simulation_batch: { requested_count: 5, combatants: {
          player_characters(:aragorn).combatant.id => combatant_params("party_one"), goblin.combatant.id => entry.merge(key => typed)
        } } }
      end

      assert_response :unprocessable_entity, "#{key} #{typed.inspect}"
      assert_select "#error_explanation", text: key == :quantity ? /Goblin: quantidade deve ser um número inteiro entre 1 e 20/ : /Goblin: HP inicial deve estar entre 1 e 7/
      entry.merge(key => typed).except(:side).each { |field, value| assert_select ".sim-side--party_two .sim-card input[name$='[#{field}]'][value='#{value}']" }
    end
  end

  test "create refuses a starting resource above its maximum and keeps what was typed on the card" do
    battle_master = player_characters(:battle_master_seven)
    superiority = class_features(:fighter_battle_master_combat_superiority)
    field = "simulation_batch[combatants][#{battle_master.combatant.id}][resources][uses][#{superiority.id}]"

    assert_no_enqueued_jobs do
      post simulation_batches_url, params: { simulation_batch: { requested_count: 5, combatants: {
        battle_master.combatant.id => combatant_params("party_one", resources: { uses: { superiority.id => "5" } }),
        player_characters(:merlin).combatant.id => combatant_params("party_two")
      } } }
    end

    assert_response :unprocessable_entity
    assert_select "#error_explanation", text: /Battle Master Seven: Superiority Dice deve estar entre 0 e 4/
    assert_select ".sim-side--party_one .sim-card .sim-field.is-edited" do
      assert_select "label", text: "Superiority Dice"
      assert_select "input[name='#{field}'][value='5'][max='4'][data-blueprint='4']"
    end
  end

  test "show tags only the adjusted resources and lists them all in a popover" do
    battle_master, merlin = player_characters(:battle_master_seven), player_characters(:merlin)
    superiority = class_features(:fighter_battle_master_combat_superiority)
    batch = SimulationBatch.create!(requested_count: 1, combatants: {
      battle_master.combatant.id => combatant_params("party_one", resources: { uses: { superiority.id => "0" } }),
      merlin.combatant.id => combatant_params("party_two")
    })

    get simulation_batch_url(batch)

    assert_select ".sim-side--party_one .sim-roster__item" do
      assert_select ".sim-tag", text: "Superiority Dice 0/4"
      assert_select ".sim-tag", text: /Second Wind/, count: 0
      popover = "resources_#{battle_master.combatant.id}"
      assert_select "button[popovertarget='#{popover}']", text: /Ver recursos/
      assert_select "##{popover}[popover] tbody tr", count: 3 do |rows|
        assert_equal [ "Action Surge 1 1", "Second Wind 1 1", "Superiority Dice 0 • 4" ], rows.map { |row| row.text.squish }
      end
    end
  end

  test "show lists a monster once with its quantity, its CR and no weapon, and repeating brings the quantity back" do
    goblin = create_goblin
    post simulation_batches_url, params: { simulation_batch: { requested_count: 5, combatants: {
      player_characters(:aragorn).combatant.id => combatant_params("party_one"),
      goblin.combatant.id => { side: "party_two", quantity: 4, max_hit_points: 7, current_hit_points: 6, armor_class: 15, defenses: { fire: "R" } }
    } } }
    batch = SimulationBatch.last

    get simulation_batch_url(batch)
    assert_select ".sim-side--party_two" do
      assert_select ".sim-side__count", text: "4 combatentes"
      assert_select ".sim-roster__item", count: 1
      assert_select ".sim-roster__head strong", text: "Goblin ×4"
      assert_select ".sim-roster__head span", text: "Monstro · CR 1/4"
      assert_select ".sim-roster__stats", text: "HP 6/7 · CA 15"
      assert_select ".sim-tag", text: "R fogo"
    end
    assert_select ".sim-side--party_one .sim-roster__head strong", text: "Aragorn"

    get new_simulation_batch_url(from: batch.id)
    assert_select ".sim-side--party_two .sim-card input[name$='[quantity]'][value='4']"
    assert_select ".sim-side--party_two .sim-card .sim-field.is-edited", count: 1 # the HP, never the quantity

    batch.update_columns(combatant_settings: batch.combatant_settings.deep_merge(goblin.combatant.id.to_s => { "quantity" => 1 }))
    get simulation_batch_url(batch)
    assert_select ".sim-side--party_two .sim-roster__head strong", text: "Goblin"
    assert_select ".sim-side--party_two .sim-side__count", text: "1 combatente"
  end

  test "a monster's maximum HP: a refused one comes back as typed, and the page shows the informed or the rolled one" do
    goblin, aragorn = create_goblin, player_characters(:aragorn).combatant.id
    goblin_params = ->(**overrides) { { side: "party_two", quantity: 2, max_hit_points: 10, current_hit_points: 10, armor_class: 15, defenses: {} }.merge(overrides) }

    post simulation_batches_url, params: { simulation_batch: { requested_count: 1, combatants: { aragorn => combatant_params("party_one"), goblin.combatant.id => goblin_params.(max_hit_points: 13) } } }
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Goblin: HP máximo deve estar entre 2 e 12/
    assert_select ".sim-card input[name$='[max_hit_points]'][value='13'][min='2'][max='12']"
    assert_select ".sim-card .form-text", text: "2d6 · 2–12"

    post simulation_batches_url, params: { simulation_batch: { requested_count: 1, combatants: { aragorn => combatant_params("party_one"), goblin.combatant.id => goblin_params.() } } }
    get simulation_batch_url(SimulationBatch.last)
    assert_select ".sim-side--party_two .sim-roster__stats", text: "HP 10/10 · CA 15"

    post simulation_batches_url, params: { simulation_batch: { requested_count: 1, combatants: {
      aragorn => combatant_params("party_one"), goblin.combatant.id => goblin_params.(roll_hit_points: "true").except(:max_hit_points, :current_hit_points)
    } } }
    batch = SimulationBatch.last
    get simulation_batch_url(batch)
    assert_select ".sim-side--party_two .sim-roster__stats", text: "HP 2d6 por cópia (2–12) · CA 15"

    get new_simulation_batch_url(from: batch.id)
    assert_select ".sim-side--party_two .sim-card" do
      assert_select "input.btn-check[checked]"
      assert_select "input[name$='[roll_hit_points]'][value='true']"
      assert_select "input[name$='[max_hit_points]'][disabled]"
      assert_select "input[name$='[current_hit_points]'][disabled]"
    end
  end

  private

    def create_goblin
      SeedData.load_monster(SeedData::ROOT.join("monsters/goblin.yml"))
      Monster.find_by!(name: "Goblin")
    end

    def combatant_params(side, **overrides)
      { side:, current_hit_points: 8, armor_class: 16, attack_bonus: 4, damage_dice: "1d8", damage_type: "slashing", defenses: {} }.merge(overrides)
    end
end
