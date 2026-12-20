module SimulationBatchesHelper
  SIDES = { "party_one" => "A", "party_two" => "B" }.freeze
  DEFENSE_LABELS = { "R" => "Resistência", "I" => "Imunidade", "V" => "Vulnerabilidade" }.freeze

  def simulation_sides
    SIDES
  end

  def defense_labels
    DEFENSE_LABELS
  end

  def format_milliseconds(milliseconds)
    return "—" if milliseconds.nil?

    seconds = milliseconds / 1000.0
    if seconds < 1 then "#{milliseconds.round} ms"
    elsif seconds < 60 then "#{number_with_precision(seconds, precision: 1, separator: ",")} s"
    else "#{(seconds / 60).floor} min #{(seconds % 60).round} s"
    end
  end

  def share(count, total)
    total.zero? ? 0.0 : 100.0 * count.to_i / total
  end

  def format_share(value)
    number_to_percentage(value, precision: 1, separator: ",")
  end

  def combatant_meta(sheet)
    sheet.combatant.monster? ? "Monstro · #{challenge_rating_label(sheet)}" : "#{sheet.player_class.name} · nível #{sheet.level}"
  end

  def challenge_rating_label(monster)
    rating = monster.challenge_rating.to_r
    "CR #{rating.denominator == 1 ? rating.to_i : rating}"
  end

  # The numbers the engine rolls: a character's sheet adds its modifiers to the weapon's.
  def weapons_line(sheet, weapons)
    weapons.map do |weapon|
      reach = weapon.ranged_weapon? ? "distância #{weapon.range_in_squares} q" : "alcance #{weapon.range_in_squares} q"
      "#{weapon.name} #{format("%+d", sheet.weapon_attack_bonus(weapon))}, #{sheet.weapon_damage_roll(weapon)} " \
        "#{damage_type_labels[weapon.damage_type].to_s.downcase} (#{reach})"
    end.join(" + ")
  end

  def combat_line(settings, sheet)
    [ hit_points_line(settings, sheet), "CA #{settings["armor_class"]}" ].join(" · ")
  end

  private

    def hit_points_line(settings, sheet)
      return "HP #{settings["current_hit_points"]}/#{settings.fetch("max_hit_points", sheet.max_hit_points)}" unless settings["roll_hit_points"] == true

      range = sheet.hit_points_range
      "HP #{sheet.hit_dice} por cópia (#{range.min}–#{range.max})"
    end
end
