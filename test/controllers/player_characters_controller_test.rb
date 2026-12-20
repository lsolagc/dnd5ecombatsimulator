require "test_helper"

class PlayerCharactersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @player_character = player_characters(:aragorn)
  end

  test "should get index" do
    get player_characters_url
    assert_response :success
  end

  test "should get new" do
    get new_player_character_url
    assert_response :success
  end

  test "should create player_character" do
    assert_difference("PlayerCharacter.count") do
      post player_characters_url, params: { player_character: { level: @player_character.level, name: @player_character.name, player_class_id: @player_character.player_class_id, combatant_attributes: { armor_class: 15, strength: 14, weapons_attributes: { "0" => { name: "Espada", damage_dice: "1d8" } } } } }
    end

    assert_redirected_to player_character_url(PlayerCharacter.last)
  end

  test "create saves the weapon list, the range typed in squares and kept in feet, and refuses a character without a weapon" do
    weapons = { "0" => { name: "Espada longa", attack_type: "melee_weapon", range_in_squares: "1", attack_bonus: "5", damage_dice: "1d8", damage_type: "slashing" },
                "1" => { name: "Arco curto", attack_type: "ranged_weapon", range_in_squares: "16", attack_bonus: "4", damage_dice: "1d6", damage_type: "piercing" },
                "2" => { name: "Removida", damage_dice: "1d4", _destroy: "1" } }
    post player_characters_url, params: { player_character: { level: 1, name: "Arqueira", player_class_id: @player_character.player_class_id,
                                                               combatant_attributes: { armor_class: 14, weapons_attributes: weapons } } }

    weapons = PlayerCharacter.find_by!(name: "Arqueira").weapons
    assert_equal [ [ "Espada longa", "melee_weapon", 5 ], [ "Arco curto", "ranged_weapon", 80 ] ], weapons.map { [ it.name, it.attack_type, it.range ] }

    assert_no_difference("PlayerCharacter.count") do
      post player_characters_url, params: { player_character: { level: 1, name: "Desarmado", player_class_id: @player_character.player_class_id,
                                                                 combatant_attributes: { armor_class: 14 } } }
    end
    assert_response :unprocessable_entity
  end

  test "update removes a weapon marked for destruction, never the last one" do
    combatant = @player_character.combatant
    sword = combatant.weapons.first
    bow = combatant.weapons.create!(name: "Arco curto", attack_type: :ranged_weapon, range: 80, damage_dice: "1d6")

    patch player_character_url(@player_character), params: { player_character: { combatant_attributes: { id: combatant.id, weapons_attributes: { "0" => { id: sword.id, _destroy: "1" } } } } }
    assert_equal [ bow ], combatant.weapons.reload.to_a

    patch player_character_url(@player_character), params: { player_character: { combatant_attributes: { id: combatant.id, weapons_attributes: { "0" => { id: bow.id, _destroy: "1" } } } } }
    assert_response :unprocessable_entity
    assert_equal [ bow ], combatant.weapons.reload.to_a
  end

  test "should show player_character" do
    get player_character_url(@player_character)
    assert_response :success
  end

  test "show lists each defended damage type with its flag, and only those" do
    @player_character.combatant.update!(defenses: { "fire" => "I", "cold" => "V" })

    get player_character_url(@player_character)

    assert_select ".wizard-chip--active", count: 2
    assert_select ".wizard-chip--active", text: /#{ApplicationHelper::DAMAGE_TYPE_LABELS["fire"]}\s+I/
    assert_select ".wizard-chip--active", text: /#{ApplicationHelper::DAMAGE_TYPE_LABELS["cold"]}\s+V/
  end

  test "update ignores damage_type_flags that are not a list of flags" do
    patch player_character_url(@player_character), params: { player_character: { name: @player_character.name, damage_type_flags: "foo" } }

    assert_redirected_to player_character_url(@player_character)
  end

  test "should get edit" do
    get edit_player_character_url(@player_character)
    assert_response :success
  end

  test "should update player_character" do
    patch player_character_url(@player_character), params: { player_character: { level: @player_character.level, name: @player_character.name, player_class_id: @player_character.player_class_id } }
    assert_redirected_to player_character_url(@player_character)
  end

  test "create with max_hit_points_input persists the override, not the automatic calculation" do
    assert_difference("PlayerCharacter.count") do
      post player_characters_url, params: { player_character: { level: @player_character.level, name: @player_character.name, player_class_id: @player_character.player_class_id, max_hit_points_input: 777, combatant_attributes: { armor_class: 15, strength: 14, weapons_attributes: { "0" => { name: "Espada", damage_dice: "1d8" } } } } }
    end

    assert_equal 777, PlayerCharacter.last.reload.max_hit_points
  end

  test "create without max_hit_points_input keeps the automatic calculation" do
    post player_characters_url, params: { player_character: { level: @player_character.level, name: @player_character.name, player_class_id: @player_character.player_class_id, combatant_attributes: { armor_class: 15, strength: 14, weapons_attributes: { "0" => { name: "Espada", damage_dice: "1d8" } } } } }

    assert_not_equal 777, PlayerCharacter.last.reload.max_hit_points
  end

  test "create with an out-of-range max_hit_points_input is rejected" do
    assert_no_difference("PlayerCharacter.count") do
      post player_characters_url, params: { player_character: { level: @player_character.level, name: @player_character.name, player_class_id: @player_character.player_class_id, max_hit_points_input: 0, combatant_attributes: { armor_class: 15, strength: 14, weapons_attributes: { "0" => { name: "Espada", damage_dice: "1d8" } } } } }
    end

    assert_response :unprocessable_entity
  end

  test "update with max_hit_points_input persists the override on the combatant" do
    patch player_character_url(@player_character), params: { player_character: { level: @player_character.level, name: @player_character.name, player_class_id: @player_character.player_class_id, max_hit_points_input: 321 } }

    assert_redirected_to player_character_url(@player_character)
    assert_equal 321, PlayerCharacter.includes(:combatant).find(@player_character.id).max_hit_points
  end

  test "should destroy player_character" do
    assert_difference("PlayerCharacter.count", -1) do
      delete player_character_url(@player_character)
    end

    assert_redirected_to player_characters_url
  end
end
