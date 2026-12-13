class SimulationBatch < ApplicationRecord
  MAX_SIMULATIONS = 1000
  MAX_SEED = 2**63 - 1
  MAX_QUANTITY = 20
  DICE_FORMAT = /\A[1-9]\d*d[1-9]\d*\z/
  # Parallel workers can finish many simulations a second: push progress at most this often.
  PROGRESS_BROADCAST_INTERVAL = 0.2.seconds

  has_many :simulation_runs, -> { order(:id) }

  enum :status, %w[ pending running completed cancelled failed ].index_by(&:itself), default: "pending"

  # A fixed seed always means exactly one (reproducible) simulation.
  before_validation { self.requested_count = 1 if seed.present? }
  before_validation :snapshot_blueprint_settings
  before_validation :snapshot_gambit_settings

  validates :requested_count, numericality: { only_integer: true, in: 1..MAX_SIMULATIONS }
  validates :seed, numericality: { only_integer: true, in: 0..MAX_SEED }, allow_nil: true
  validate :both_sides_have_distinct_existing_combatants

  # The combat parameters a saved sheet (the blueprint) brings into an experiment, by kind: .okf/architecture/simulation-batches.md
  def self.blueprint_settings(sheet)
    combatant = sheet.combatant
    settings = { "current_hit_points" => sheet.max_hit_points, "armor_class" => combatant.armor_class, "defenses" => combatant.defenses.to_h }
    return settings.merge("quantity" => 1, "max_hit_points" => sheet.max_hit_points, "roll_hit_points" => false) if combatant.monster?

    settings.merge("attack_bonus" => combatant.attack_bonus, "damage_dice" => combatant.damage_dice, "damage_type" => combatant.damage_type,
                   "resources" => starting_resources(resource_limits(sheet)))
  end

  # A character's limited resources (none with a maximum of 0: nothing to adjust), frozen into the experiment when it is created: { "uses" => { feature id => { "name", "max" } },
  # "spell_slots" => { level => max } }. No maximum rolls dice in the 5e rules: .okf/models/feature-resources.md
  def self.resource_limits(sheet)
    features = sheet.feature_unlocks.to_h { |unlock| [ unlock.class_feature_id, unlock.class_feature ] }
    uses = Combat::FeatureBook.new(sheet).initial_uses.select { |_id, max| max.positive? }.to_h do |id, max|
      [ id.to_s, { "name" => features[id].resource_name.presence || features[id].name, "max" => max } ]
    end
    { "uses" => uses, "spell_slots" => sheet.spell_slots.select { |_level, slots| slots.positive? }.transform_keys(&:to_s) }
  end

  # Every resource at its maximum, or at its start in +given+ ({ kind => { key => n } }); anything else in +given+ is dropped.
  def self.starting_resources(limits, given = {})
    limits.to_h do |kind, maxima|
      starts = given.is_a?(Hash) && given[kind].is_a?(Hash) ? given[kind] : {}
      [ kind, maxima.to_h { |key, limit| [ key, starts.fetch(key) { kind == "uses" ? limit["max"] : limit } ] } ]
    end
  end

  # One resource as the card, the experiment page and the errors show it: kind and key address it in resources.
  Resource = Data.define(:kind, :key, :name, :max)

  # The resources of +limits+ (see resource_limits): features' uses by name, then spell slots by level (jsonb keeps no key order).
  def self.resource_list(limits)
    uses = limits.to_h.fetch("uses", {}).map { |key, limit| Resource.new(kind: "uses", key:, name: limit["name"], max: limit["max"]) }
    slots = limits.to_h.fetch("spell_slots", {}).map { |key, max| Resource.new(kind: "spell_slots", key:, name: "Espaços de #{key}º nível", max:) }
    uses.sort_by(&:name) + slots.sort_by { |slot| slot.key.to_i }
  end

  # Reads the form's { combatant id => { "side" => ..., settings } } into the sides and combatant_settings: .okf/architecture/simulation-batches.md
  def combatants=(entries)
    entries = entries.to_h.deep_stringify_keys
    self.party_one_ids = entries.select { |_id, entry| entry["side"] == "party_one" }.keys.map(&:to_i)
    self.party_two_ids = entries.select { |_id, entry| entry["side"] == "party_two" }.keys.map(&:to_i)
    self.combatant_settings = entries.transform_values do |entry|
      {
        "current_hit_points" => to_integer(entry["current_hit_points"]),
        "armor_class" => to_integer(entry["armor_class"]),
        "attack_bonus" => to_integer(entry["attack_bonus"]),
        "damage_dice" => entry["damage_dice"].to_s.strip.downcase,
        "damage_type" => entry["damage_type"].to_s,
        "defenses" => (entry["defenses"] || {}).to_h.compact_blank,
        "quantity" => to_integer(entry["quantity"]),
        "max_hit_points" => to_integer(entry["max_hit_points"]),
        "roll_hit_points" => entry["roll_hit_points"].to_s == "true",
        "resources" => hash_or_empty(entry["resources"]).transform_values { |starts| hash_or_empty(starts).transform_values { |start| to_integer(start) } }
      }
    end
  end

  # A new, unsaved experiment with the same combatants and parameters, ready to be tweaked and run again.
  # The names are left out: the new batch freezes each combatant's name as it is then.
  def rerun
    SimulationBatch.new(slice(:party_one_ids, :party_two_ids, :requested_count, :seed)
      .merge(combatant_settings: combatant_settings.transform_values { |settings| settings.except("name", "resource_limits") }))
  end

  def settings_for(sheet)
    combatant_settings[sheet.combatant.id.to_s] || self.class.blueprint_settings(sheet)
  end

  def finished?
    completed? || cancelled? || failed?
  end

  # Fresh, read-only instances on every call, with the experiment's parameters applied in memory on top of
  # the blueprint: the simulator only reads them (a save raises ActiveRecord::ReadOnlyRecord).
  def party_one
    build_party(party_one_ids)
  end

  def party_two
    build_party(party_two_ids)
  end

  # The experiment's starting HP, { combatant id => HP }, for Combat::Simulator's hit_points:.
  def hit_points
    (party_one_ids + party_two_ids).index_with { |id| combatant_settings.dig(id.to_s, "current_hit_points") }
  end

  # The monsters' informed maximum HP, { combatant id => HP }, for Combat::Simulator's max_hit_points:. Characters, and an
  # experiment saved before it existed, have none: the sheet's.
  def max_hit_points
    (party_one_ids + party_two_ids).index_with { |id| combatant_settings.dig(id.to_s, "max_hit_points") }.compact
  end

  # The combatant ids whose copies roll their maximum HP in every simulation, for Combat::Simulator's roll_hit_points:.
  def roll_hit_points
    (party_one_ids + party_two_ids).select { |id| combatant_settings.dig(id.to_s, "roll_hit_points") == true }
  end

  # The characters' starting resources, { combatant id => { "uses" => ..., "spell_slots" => ... } }, for Combat::Simulator's
  # resources:. An experiment saved before they existed has none: its characters start full.
  def resources
    (party_one_ids + party_two_ids).index_with { |id| combatant_settings.dig(id.to_s, "resources") }.compact
  end

  def cancel!
    update!(status: "cancelled") unless finished?
  end

  # The status changes below are single conditional UPDATEs: several worker processes run one batch at once.
  def start!
    SimulationBatch.where(id:, status: "pending").update_all(status: "running", started_at: Time.current)
  end

  # True for the one worker whose simulation was the last one in.
  def complete_if_done!
    SimulationBatch.where(id:, status: "running")
      .where("(SELECT COUNT(*) FROM simulation_runs WHERE simulation_runs.simulation_batch_id = simulation_batches.id) >= requested_count")
      .update_all(status: "completed", updated_at: Time.current) == 1
  end

  def fail!(message)
    SimulationBatch.where(id:, status: %w[ pending running ]).update_all(status: "failed", error_message: message, updated_at: Time.current)
  end

  # Morphs the experiment page's status frame (progress or result) for everyone watching it. Throttled
  # across workers unless forced (the final state must always get through).
  def broadcast_progress(force: false)
    return unless force || claim_progress_broadcast

    reload
    broadcast_update_to self, target: "batch_status", partial: "simulation_batches/status", locals: { batch: self }, attributes: { method: :morph }
  end

  # Simulations finished per second of wall-clock time since the first one started.
  def simulations_per_second
    return if started_at.nil?

    elapsed = Time.current - started_at
    simulation_runs.count / elapsed if elapsed.positive?
  end

  # Bypasses the query cache jobs run under: the cancel comes from the web process, whose UPDATE
  # doesn't clear a worker's cache, so a cached answer would never see it.
  def cancelled_in_database?
    SimulationBatch.uncached { SimulationBatch.where(id:, status: "cancelled").exists? }
  end

  def average_elapsed_ms
    simulation_runs.average(:elapsed_ms)
  end

  def summary
    runs = simulation_runs.unscope(:order)
    {
      total: runs.count,
      wins: runs.group(:winning_party).count,
      healing_done: runs.sum(:healing_done),
      healing_wasted: runs.sum(:healing_wasted),
      max_round_damage: runs.maximum(:max_round_damage).to_i
    }
  end

  # The download (simulacoes-batch-<id>.json): see SimulationBatch::LogExport.
  def logs_json
    LogExport.new(self).json
  end

  private

    def claim_progress_broadcast
      SimulationBatch.where(id:)
        .where("progress_broadcast_at IS NULL OR progress_broadcast_at < ?", PROGRESS_BROADCAST_INTERVAL.ago)
        .update_all(progress_broadcast_at: Time.current) == 1
    end

    # An edited payload can put anything where a hash goes: anything else reads as no value (the snapshot then fills in the sheet's).
    def hash_or_empty(value)
      value.is_a?(Hash) ? value : {}
    end

    # The text itself when it is no integer: the validations refuse it and the form shows it as typed.
    def to_integer(value)
      text = value.to_s.strip
      Integer(text, 10, exception: false) || text
    end

    # A monster's sheet comes once per copy, the same instance.
    def build_party(ids)
      sheets(ids).flat_map { |sheet| [ apply_settings(sheet) ] * quantity_of(sheet) }
    end

    # How many copies of the sheet fight: a character is always one.
    def quantity_of(sheet)
      sheet.combatant.monster? ? settings_for(sheet).fetch("quantity", 1) : 1
    end

    # The sheets whose Combatants have these ids, each once.
    def sheets(combatant_ids)
      PlayerCharacter.includes(:combatant, :player_class).where(id: Combatant.player_characters.where(id: combatant_ids).select(:combatable_id)) +
        Monster.includes(:combatant, :monster_features).where(id: Combatant.monsters.where(id: combatant_ids).select(:combatable_id))
    end

    def apply_settings(sheet)
      settings = settings_for(sheet)
      combatant = sheet.combatant

      combatant.assign_attributes(settings.slice("armor_class", "attack_bonus", "damage_dice", "damage_type"))
      combatant.defenses = settings["defenses"] || {}
      combatant.readonly!
      sheet.tap(&:readonly!)
    end

    def blueprints
      @blueprints ||= sheets(party_one_ids + party_two_ids).index_by { |sheet| sheet.combatant.id }
    end

    # One settings entry per selected combatant with its kind's keys, missing ones from the blueprint, the name frozen once: .okf/architecture/simulation-batches.md
    def snapshot_blueprint_settings
      self.party_one_ids = party_one_ids.compact.uniq
      self.party_two_ids = party_two_ids.compact.uniq
      @blueprints = nil
      self.combatant_settings = blueprints.to_h do |id, sheet|
        blueprint = self.class.blueprint_settings(sheet)
        settings = combatant_settings[id.to_s] || blueprint
        settings = new_settings(sheet, settings, blueprint) if new_record?
        [ id.to_s, settings ]
      end
    end

    # The kind's keys (any missing from the blueprint) and the name frozen; a rolled monster's HP fields, unread, the blueprint's;
    # a character's resources checked against limits frozen from the sheet, not the form.
    def new_settings(sheet, settings, blueprint)
      settings = settings.slice("name", *blueprint.keys).reverse_merge("name" => sheet.name, **blueprint)
      settings.merge!(blueprint.slice("max_hit_points", "current_hit_points")) if settings["roll_hit_points"] == true
      return settings unless blueprint.key?("resources")

      limits = self.class.resource_limits(sheet)
      settings.merge("resources" => self.class.starting_resources(limits, settings["resources"]), "resource_limits" => limits)
    end

    # Copies each combatant's gambits (every rule, in priority order) once, when the batch is created:
    # every run simulates from this copy, so editing the rules later changes neither the runs nor the log.
    def snapshot_gambit_settings
      self.gambit_settings = blueprints.to_h do |id, sheet|
        [ id.to_s, gambit_settings[id.to_s] || sheet.gambits.sort_by(&:position).map(&:snapshot) ]
      end
    end

    def both_sides_have_distinct_existing_combatants
      if party_one_ids.empty? || party_two_ids.empty?
        errors.add(:base, "Cada lado do combate precisa de pelo menos um combatente")
      elsif party_one_ids.intersect?(party_two_ids)
        errors.add(:base, "Um combatente não pode estar nos dois lados")
      elsif blueprints.size != (party_one_ids + party_two_ids).size
        errors.add(:base, "Combatente inexistente selecionado")
      else
        blueprints.each_value { |sheet| validate_settings(sheet) }
      end
    end

    def validate_settings(sheet)
      settings = combatant_settings[sheet.combatant.id.to_s]
      armor_class = settings["armor_class"]

      problems = hit_point_problems(sheet, settings)
      problems << "CA deve ser um número inteiro a partir de 0" unless armor_class.is_a?(Integer) && armor_class >= 0
      problems.concat(sheet.combatant.monster? ? quantity_problems(quantity_of(sheet)) : weapon_problems(settings))
      problems << "defesas inválidas" unless valid_defenses?(settings["defenses"] || {})
      problems.concat(resource_problems(settings))
      problems.each { |problem| errors.add(:base, "#{sheet.name}: #{problem}") }
    end

    # A rolled monster's are not read. An informed maximum within the hit dice's range (else the starting HP goes up to the sheet's).
    def hit_point_problems(sheet, settings)
      return [] if settings["roll_hit_points"] == true

      problems = []
      max = settings.fetch("max_hit_points", sheet.max_hit_points)
      if sheet.combatant.monster? && !(max.is_a?(Integer) && sheet.hit_points_range.cover?(max))
        range = sheet.hit_points_range
        problems << "HP máximo deve estar entre #{range.min} e #{range.max}"
        max = sheet.max_hit_points
      end
      hit_points = settings["current_hit_points"]
      problems << "HP inicial deve estar entre 1 e #{max}" unless hit_points.is_a?(Integer) && hit_points.between?(1, max)
      problems
    end

    def quantity_problems(quantity)
      quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY) ? [] : [ "quantidade deve ser um número inteiro entre 1 e #{MAX_QUANTITY}" ]
    end

    def weapon_problems(settings)
      problems = []
      problems << "bônus de ataque deve ser um número inteiro" unless settings["attack_bonus"].is_a?(Integer)
      problems << "dano deve ter o formato 1d8" unless DICE_FORMAT.match?(settings["damage_dice"].to_s)
      problems << "tipo de dano inválido" unless Combatant::Defenses::TYPES.include?(settings["damage_type"])
      problems
    end

    def resource_problems(settings)
      self.class.resource_list(settings["resource_limits"]).filter_map do |resource|
        start = settings.dig("resources", resource.kind, resource.key)
        "#{resource.name} deve estar entre 0 e #{resource.max}" unless start.is_a?(Integer) && start.between?(0, resource.max)
      end
    end

    def valid_defenses?(defenses)
      return false unless defenses.is_a?(Hash)

      Combatant::Defenses.new(defenses)
      true
    rescue ArgumentError
      false
    end
end
