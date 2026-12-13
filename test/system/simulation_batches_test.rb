require "application_system_test_case"
require "net/http"

class SimulationBatchesTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  # Workers push progress over Action Cable. The test adapter never reaches the browser, so these tests
  # deliver broadcasts in-process to the app server Capybara runs.
  setup do
    @cable_config = ActionCable.server.config.cable
    ActionCable.server.config.cable = { "adapter" => "async" }
    ActionCable.server.config.disable_request_forgery_protection = true
    ActionCable.server.restart
  end

  teardown do
    ActionCable.server.config.cable = @cable_config
    ActionCable.server.config.disable_request_forgery_protection = false
    ActionCable.server.restart
  end

  test "starts a character with fewer resources, shown as an adjustment on the card and a tag on the result" do
    visit new_simulation_batch_url
    add :party_one, :battle_master_seven
    add :party_two, :merlin

    within card(:battle_master_seven) do
      assert_field "Superiority Dice", with: "4"
      find("button[aria-label='Um a mais: Superiority Dice']").click
      assert_field "Superiority Dice", with: "4" # never past the maximum
      assert_no_text "ajuste"

      4.times { find("button[aria-label='Um a menos: Superiority Dice']").click }
      find("button[aria-label='Um a menos: Superiority Dice']").click
      assert_field "Superiority Dice", with: "0" # never below 0
      assert_text "1 ajuste"
      assert_selector ".sim-field.is-edited", text: "Superiority Dice"

      click_on "Restaurar ficha"
      assert_field "Superiority Dice", with: "4"
      assert_no_text "ajuste"

      fill_in "Superiority Dice", with: 0
      assert_text "1 ajuste"
    end
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_resources_new.png"))

    fill_in "Simulações", with: 1
    click_on "Iniciar experimento"
    assert_selector ".sim-tag", text: "Superiority Dice 0/4"
    assert_no_selector ".sim-tag", text: "Second Wind"

    within(".sim-side--party_one") { click_on "Ver recursos" }
    within("[popover]:popover-open") do
      assert_text "Battle Master Seven: recursos no início"
      assert_selector "tr", text: "Superiority Dice 0 • 4"
    end
    button, popover = evaluate_script(<<~JS)
      [document.querySelector(".sim-side--party_one [popovertarget]").getBoundingClientRect().toJSON(), document.querySelector("[popover]:popover-open").getBoundingClientRect().toJSON()]
    JS
    assert_in_delta button["bottom"] + 6, popover["top"], 1, "anchored just below its button, not centered"
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_resources_show.png"))

    send_keys :escape
    assert_no_selector "[popover]:popover-open"
    assert_equal 0, SimulationBatch.last.combatant_settings.dig(player_characters(:battle_master_seven).combatant.id.to_s, "resources", "uses",
                                                                  class_features(:fighter_battle_master_combat_superiority).id.to_s)
  end

  test "builds an experiment with edited parameters, runs it and shows the result" do
    visit new_simulation_batch_url

    add :party_one, :aragorn
    add :party_one, :elora
    add :party_two, :aragorn_copy
    assert_text "2 contra 1 · 100 simulações"

    within card(:aragorn) do
      fill_in "CA", with: 19
      fill_in "HP inicial", with: 7
      find("summary", text: "Defesas").click
      click_on "fogo"
      assert_text "3 ajustes"
      assert_selector ".sim-field.is-edited[data-field=armor_class]"
    end
    fill_in "Simulações", with: 5
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_new.png"))

    click_on "Iniciar experimento"
    assert_text "0 / 5 simulações finalizadas"
    assert_text "HP 7/12 · CA 19 · +0 · 1d4 concussão"
    assert_selector ".sim-tag", text: "R fogo"
    assert_stream_connected
    assert_enqueued_jobs 5, only: SimulationRunJob
    perform_enqueued_jobs

    # The workers push the result to the open page: no reload, no polling.
    within("#batch_summary") do
      assert_text "Vitórias do lado A"
      assert_text "Vitórias do lado B"
      assert_text "Sem vencedor"
    end
    assert_text "Cura realizada"
    assert_text "Cura desperdiçada"
    assert_text "Maior dano em um round"

    batch = SimulationBatch.last
    assert batch.completed?
    assert_equal 5, batch.simulation_runs.count
    assert_equal 5, batch.simulation_runs.distinct.count(:seed), "every simulation gets its own seed"
    assert_equal({ "fire" => "R" }, batch.combatant_settings[player_characters(:aragorn).combatant.id.to_s]["defenses"])
    assert_equal 16, player_characters(:aragorn).reload.armor_class, "the character sheet is not changed"
    assert_link "Baixar logs (JSON)"
  end

  test "a seeded experiment runs exactly one simulation, summarizes it and downloads its log" do
    visit new_simulation_batch_url

    add :party_one, :aragorn
    add :party_one, :elora
    add :party_two, :merlin
    add :party_two, :aragorn_copy
    fill_in "Seed (opcional)", with: "42"
    assert_field "Simulações", with: "1", disabled: true
    assert_text "2 contra 2 · 1 simulação"
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_seed.png"))

    click_on "Iniciar experimento"
    assert_text "Seed 42: rolagens reproduzíveis"
    assert_stream_connected
    perform_enqueued_jobs

    run = SimulationBatch.last.simulation_runs.sole
    assert_equal 42, run.seed
    { "Vitórias do lado A" => run.winning_party == "party_one" ? "100,0%" : "0,0%",
      "Vitórias do lado B" => run.winning_party == "party_two" ? "100,0%" : "0,0%" }.each do |label, value|
      assert_selector "#batch_summary .sim-legend__item", text: /#{label}\s+#{Regexp.escape(value)}\s/
    end
    { "Cura realizada" => run.healing_done, "Cura desperdiçada" => run.healing_wasted, "Maior dano em um round" => run.max_round_damage }.each do |label, value|
      assert_selector ".sim-tile", text: /#{label}\s+#{value}\s/
    end
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_summary.png"))

    log = download_json(find_link("Baixar logs (JSON)")[:href])
    assert_equal [ [ 1, 42 ] ], log["simulations"].map { |simulation| simulation.values_at("simulation", "seed") }
    assert_equal run.result["round_log"], log.dig("simulations", 0, "round_log")
    assert_equal 42, log.dig("header", "batch", "seed")
    assert_equal [ 2, 2 ], log.dig("header", "parties").values.map(&:size)
  end

  test "repeating an experiment brings back its combatants and parameters to tweak" do
    aragorn = player_characters(:aragorn)
    batch = SimulationBatch.create!(requested_count: 30, status: "completed", combatants: {
      aragorn.combatant.id => { side: "party_one", current_hit_points: 9, armor_class: 21, attack_bonus: 0, damage_dice: "1d4", damage_type: "bludgeoning" },
      player_characters(:merlin).combatant.id => { side: "party_two", current_hit_points: 8, armor_class: 12, attack_bonus: 0, damage_dice: "1d4", damage_type: "bludgeoning" }
    })

    visit simulation_batch_url(batch)
    click_on "Repetir com ajustes"

    within card(:aragorn) do
      assert_field "CA", with: "21"
      assert_field "HP inicial", with: "9"
      click_on "Restaurar ficha"
      assert_field "CA", with: "16"
      assert_field "HP inicial", with: aragorn.max_hit_points.to_s
      assert_no_text "ajuste"
    end
    assert_field "Simulações", with: "30"
  end

  test "a character picked for one side cannot be picked again, and removing it frees it" do
    visit new_simulation_batch_url

    add :party_one, :aragorn
    aragorn_id = player_characters(:aragorn).combatant.id.to_s
    assert find("select[data-side=party_two] option[value='#{aragorn_id}']").disabled?

    within(card(:aragorn)) { find("button[aria-label='Remover Aragorn']").click }
    assert_no_selector card(:aragorn)
    assert_not find("select[data-side=party_two] option[value='#{aragorn_id}']").disabled?
  end

  test "clearing the seed unlocks the simulation count" do
    visit new_simulation_batch_url

    fill_in "Seed (opcional)", with: "42"
    assert_field "Simulações", with: "1", disabled: true
    assert_text "Travado em 1 com seed."

    # Backspace like a user would: Selenium's clear() fires no input event.
    find_field("Seed (opcional)").send_keys(:backspace, :backspace)
    assert_field "Simulações", with: "100", disabled: false
    assert_text "De 1 a 1000."
  end

  test "refuses a combat with only one side" do
    visit new_simulation_batch_url

    add :party_one, :aragorn
    add :party_one, :elora
    assert_text "Os dois lados precisam de pelo menos um combatente"
    click_on "Iniciar experimento"

    assert_text "Cada lado do combate precisa de pelo menos um combatente"
    assert_selector card(:aragorn) # the chosen combatants survive the error
    assert_equal 0, SimulationBatch.count
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_one_side.png"))
  end

  test "refuses more than 1000 simulations and a starting HP above the sheet's maximum" do
    visit new_simulation_batch_url

    add :party_one, :aragorn
    add :party_two, :merlin
    fill_in "Simulações", with: 1001
    click_on "Iniciar experimento"
    assert_current_path new_simulation_batch_path
    assert_not_empty find_field("Simulações").evaluate_script("this.validationMessage")

    fill_in "Simulações", with: 10
    within(card(:merlin)) { fill_in "HP inicial", with: 99 }
    click_on "Iniciar experimento"
    assert_current_path new_simulation_batch_path
    assert_not_empty within(card(:merlin)) { find_field("HP inicial").evaluate_script("this.validationMessage") }
    assert_equal 0, SimulationBatch.count
  end

  test "a running experiment updates its progress live and can be interrupted" do
    batch = SimulationBatch.create!(party_one_ids: [ player_characters(:aragorn).combatant.id ], party_two_ids: [ player_characters(:merlin).combatant.id ],
                                    requested_count: 10, status: "running")
    batch.simulation_runs.create!(seed: 1, elapsed_ms: 40, outcome: "victory", winning_party: "party_one", result: {})

    visit simulation_batch_url(batch)

    assert_text "1 / 10 simulações finalizadas"
    assert_selector ".sim-progress-stats", text: /Tempo médio\s+40 ms/i
    assert_selector ".progress-bar[style*='10.0%']"
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_running.png"))

    # Another simulation finishes in a worker, which pushes the progress: the page morphs in place, so the
    # bar is the same element (kept by reference below) and its width eases to the new value instead of jumping.
    assert_stream_connected
    page.execute_script("window.progressBarBefore = document.querySelector('.progress-bar')")
    batch.simulation_runs.create!(seed: 2, elapsed_ms: 60, outcome: "victory", winning_party: "party_two", result: {})
    batch.broadcast_progress(force: true)
    assert_text "2 / 10 simulações finalizadas"
    assert_selector ".sim-progress-stats", text: /Tempo médio\s+50 ms/i
    assert_selector ".progress-bar[style*='20.0%']"
    assert evaluate_script("window.progressBarBefore === document.querySelector('.progress-bar')"), "the bar must be morphed, not replaced"

    click_on "Interromper"

    assert_text "Experimento interrompido após 2 de 10 simulações"
    assert batch.reload.cancelled?
    assert_no_button "Interromper"
    assert_selector "#batch_summary .sim-headline", text: "Empate técnico: cada lado venceu 50,0% dos combates."
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_cancelled.png"))
  end

  test "builds Campeão against 4 goblins, runs it to the end and repeats it with the quantity" do
    SeedData.load_all
    champion, goblin = PlayerCharacter.find_by!(name: "Campeão"), Monster.find_by!(name: "Goblin")
    visit new_simulation_batch_url

    find("select[data-side=party_one] optgroup[label=Personagens]").find("option[value='#{champion.combatant.id}']").select_option
    find("select[data-side=party_two] optgroup[label=Monstros]").find("option", text: "Goblin — CR 1/4").select_option
    assert_text "1 contra 1 · 100 simulações"
    assert find("select[data-side=party_one] option[value='#{goblin.combatant.id}']").disabled?

    within(goblin_card = ".sim-card[data-combatant-id='#{goblin.combatant.id}']") do
      assert_text "Monstro · CR 1/4 · HP máx. 7"
      fill_in "Quantidade", with: 4
      assert_no_text "ajuste"
    end
    assert_text "1 contra 4 · 100 simulações"
    assert_selector "[data-side-count=party_two]", text: "4 combatentes"

    # Blank (backspace like a user would), zero or fractional: the card counts as one.
    [ [ :backspace ], [ "0" ], [ :backspace, "1.5" ] ].each do |keys|
      within(goblin_card) { find_field("Quantidade").send_keys(*keys) }
      assert_text "1 contra 1 · 100 simulações"
      assert_selector "[data-side-count=party_two]", text: "1 combatente"
    end
    click_on "Iniciar experimento" # the browser refuses 1.5
    assert_current_path new_simulation_batch_path

    within goblin_card do
      fill_in "Quantidade", with: 4
      fill_in "HP inicial", with: 6
      assert_text "1 ajuste"
      click_on "Restaurar ficha"
      assert_field "HP inicial", with: "7"
      assert_field "Quantidade", with: "4"
      fill_in "HP inicial", with: 5
    end
    fill_in "Simulações", with: 3
    assert_text "1 contra 4 · 3 simulações"

    click_on "Iniciar experimento"
    assert_text "0 / 3 simulações finalizadas"
    within ".sim-side--party_two" do
      assert_text "4 combatentes"
      assert_text "Goblin ×4"
      assert_text "Monstro · CR 1/4"
      assert_text "HP 5/7 · CA 15"
    end
    assert_stream_connected
    perform_enqueued_jobs
    assert_selector "#batch_summary .sim-headline", text: "dos combates"

    batch = SimulationBatch.last
    assert batch.completed?
    assert_equal 3, batch.simulation_runs.count
    log = download_json(find_link("Baixar logs (JSON)")[:href])
    assert_equal 4, log.dig("header", "parties", "party_two", 0, "settings", "quantity")
    goblins = log["simulations"].map { |simulation| simulation["initiative"].pluck("actor_id").grep(String).sort }
    assert_equal [ (1..4).map { |number| "#{goblin.combatant.id}-#{number}" } ] * 3, goblins
    assert_equal 7, goblin.reload.max_hit_points

    click_on "Repetir com ajustes"
    within(goblin_card) { assert_field "Quantidade", with: "4" }
    assert_text "1 contra 4 · 3 simulações"
    assert_selector "[data-side-count=party_two]", text: "4 combatentes"
  end

  test "a goblin's maximum HP is informed, its starting HP following while full, or rolled for every copy in every simulation" do
    SeedData.load_all
    champion, goblin = PlayerCharacter.find_by!(name: "Campeão"), Monster.find_by!(name: "Goblin")
    visit new_simulation_batch_url
    find("select[data-side=party_one] option[value='#{champion.combatant.id}']").select_option
    find("select[data-side=party_two] option", text: "Goblin — CR 1/4").select_option

    within(goblin_card = ".sim-card[data-combatant-id='#{goblin.combatant.id}']") do
      assert_text "2d6 · 2–12"
      fill_in "HP máx.", with: 10
      assert_field "HP inicial", with: "10" # it was full: it follows
      assert_text "/10"
      assert_text "2 ajustes"
      fill_in "HP inicial", with: 4
      fill_in "HP máx.", with: 12
      assert_field "HP inicial", with: "4" # not full: it stays

      find("label", text: "Rolar").click
      assert_field "HP máx.", disabled: true
      assert_field "HP inicial", disabled: true
      assert_text "3 ajustes"
      assert_selector ".btn-check:checked + label", text: "Rolar" # its "•" is CSS

      click_on "Restaurar ficha"
      assert_field "HP máx.", with: "7", disabled: false
      assert_field "HP inicial", with: "7", disabled: false
      assert_text "/7"
      assert_no_text "ajuste"
      assert_selector ".btn-check:not(:checked) + label", text: "Rolar"

      find("label", text: "Rolar").click
      fill_in "Quantidade", with: 3
      assert_text "1 ajuste"
    end
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_rolled_new.png"))

    fill_in "Simulações", with: 2
    click_on "Iniciar experimento"
    within(".sim-side--party_two") { assert_text "HP 2d6 por cópia (2–12) · CA 15" }
    page.save_screenshot(Rails.root.join("tmp/screenshots/simulation_batch_rolled_show.png"))
    assert_stream_connected
    perform_enqueued_jobs
    assert_selector "#batch_summary .sim-headline", text: "dos combates"

    rolls = download_json(find_link("Baixar logs (JSON)")[:href])["simulations"].map { |simulation| simulation["rolled_hit_points"] }
    assert_equal [ (1..3).map { |number| "#{goblin.combatant.id}-#{number}" } ] * 2, rolls.map { |copies| copies.pluck("actor_id") }
    assert_empty rolls.flatten.pluck("max_hit_points") - (2..12).to_a

    click_on "Repetir com ajustes"
    within(goblin_card) do
      assert_field "HP máx.", disabled: true
      assert_selector ".btn-check:checked + label", text: "Rolar" # its "•" is CSS
    end
  end

  test "builds Campeão against 2 sahuagins, whose card shows the multiattacks and the rules, and runs it to the end" do
    SeedData.load_all
    champion, sahuagin = PlayerCharacter.find_by!(name: "Campeão"), Monster.find_by!(name: "Sahuagin")
    visit new_simulation_batch_url

    find("select[data-side=party_one] option[value='#{champion.combatant.id}']").select_option
    find("select[data-side=party_two] option", text: "Sahuagin — CR 1/2").select_option
    within ".sim-card[data-combatant-id='#{sahuagin.combatant.id}']" do
      assert_text "Monstro · CR 1/2 · HP máx. 22"
      assert_text "Ataque múltiplo: Mordida +3, 1d4 + 1 perfurante + Lança +3, 1d8 + 1 perfurante · Mordida +3, 1d4 + 1 perfurante + Garras +3, 1d4 + 1 cortante"
      assert_text "1. Inimigo: HP < 100% → Mordida + Lança · 2. Inimigo: qualquer → Mordida + Lança"
      assert_no_link "Editar gambits"
      assert_no_text "Armas"
      fill_in "Quantidade", with: 2
    end
    fill_in "Simulações", with: 3
    click_on "Iniciar experimento"
    assert_text "0 / 3 simulações finalizadas"
    assert_stream_connected
    perform_enqueued_jobs
    assert_selector "#batch_summary .sim-headline", text: "dos combates"

    assert SimulationBatch.last.completed?
    turns = download_json(find_link("Baixar logs (JSON)")[:href])["simulations"].flat_map { |simulation| simulation["round_log"].flat_map { |round| round["turns"] } }
    sahuagin_turns = turns.select { |turn| turn["actor_name"].start_with?("Sahuagin") }
    attacks = sahuagin_turns.map { |turn| turn["results"].pluck("weapon_slug") }
    assert_includes attacks, %w[ bite spear ]
    assert_empty attacks - [ %w[ bite spear ], %w[ bite ] ]
    assert_empty sahuagin_turns.map { |turn| turn["gambit"]["position"] } - [ 1, 2 ]
  end

  private

    def assert_stream_connected
      assert_selector "turbo-cable-stream-source[connected]", visible: :all
    end

    def add(side, fixture)
      find("select[data-side=#{side}]").find("option[value='#{player_characters(fixture).combatant.id}']").select_option
    end

    def card(fixture)
      ".sim-card[data-combatant-id='#{player_characters(fixture).combatant.id}']"
    end

    # Fetches the link from the running app server and returns the parsed JSON.
    def download_json(href)
      response = Net::HTTP.get_response(URI.join(page.current_url, href))
      assert_equal "application/json", response.content_type
      JSON.parse(response.body)
    end
end
