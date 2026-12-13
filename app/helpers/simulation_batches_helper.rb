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

  # "Guerreiro · nível 4" or "Monstro · CR 1/4"
  def combatant_meta(sheet)
    sheet.combatant.monster? ? "Monstro · #{challenge_rating_label(sheet)}" : "#{sheet.player_class.name} · nível #{sheet.level}"
  end

  # "CR 1/4", "CR 5"
  def challenge_rating_label(monster)
    rating = monster.challenge_rating.to_r
    "CR #{rating.denominator == 1 ? rating.to_i : rating}"
  end

  # "Cimitarra +4, 1d6 + 2 cortante"; a multiattack's, "Mordida +3, 1d4 + 1 perfurante + Lança +3, 1d8 + 1 perfurante"
  def weapons_line(weapons)
    weapons.map do |weapon|
      payload = weapon.effect_payload
      "#{weapon.name} #{format("%+d", payload["attack_bonus"])}, #{payload["roll"]} #{damage_type_labels[payload["damage_type"]].to_s.downcase}".strip
    end.join(" + ")
  end

  # "HP 12/12 · CA 16 · +5 · 1d8 cortante"; a monster's, whose settings have no weapon, "HP 7/10 · CA 15" (its informed maximum),
  # or rolled, "HP 2d6 por cópia (2–12) · CA 15"
  def combat_line(settings, sheet)
    line = [ hit_points_line(settings, sheet), "CA #{settings["armor_class"]}" ]
    if settings.key?("damage_dice")
      line << format("%+d", settings["attack_bonus"].to_i) << "#{settings["damage_dice"]} #{damage_type_labels[settings["damage_type"]].to_s.downcase}"
    end
    line.join(" · ")
  end

  private

    def hit_points_line(settings, sheet)
      return "HP #{settings["current_hit_points"]}/#{settings.fetch("max_hit_points", sheet.max_hit_points)}" unless settings["roll_hit_points"] == true

      range = sheet.hit_points_range
      "HP #{sheet.hit_dice} por cópia (#{range.min}–#{range.max})"
    end
end
