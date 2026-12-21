---
type: Model
title: PlayerCharacter
description: The player's character record — name, class, and level — delegating all combat stats (ability scores, max HP, armor class) to its Combatant, and computing what combat reads from the sheet (attack and damage bonuses, passives, spell slots); a simulation only reads it.
resource: app/models/player_character.rb
tags: [persistence, combat]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-12T00:00:00Z
verified: { by: human:lsolagc, at: 2026-10-11T21:21:20Z }
sources:
  - id: player-character-rb
    title: app/models/player_character.rb
    resource: ../../app/models/player_character.rb
  - id: combatant-behavior-rb
    title: app/models/concerns/combatant_behavior.rb
    resource: ../../app/models/concerns/combatant_behavior.rb
status: stable
---

# Overview

`PlayerCharacter` itself persists only `name`, `level`, and `player_class_id`.
All combat-facing stats — ability scores, `armor_class`, `max_hit_points`,
`proficiency_bonus`, resistances/vulnerabilities/immunities — are **not**
columns on this model; they live on its associated
[Combatant](/models/combatant.md) and are reached through delegation
(`delegate_ability_scores_to :combatant`, and the delegated combat accessors
added by `CombatantBehavior.behave_as_combatant`).[^player-character-rb] This
is a deliberate split from what earlier project documentation described: the
persisted "identity" record (`PlayerCharacter`) is thin, and the "sheet"
(scores, defenses, HP ceiling) is on `Combatant`.[^player-character-rb]

**A simulation never writes the character.** Current HP, spell slots left
and feature uses left belong to the `Combat::Participant` that
[Combat::Simulator](/architecture/combat-simulator.md) builds
from the character (phase 3.3); the character has no `current_hit_points`
any more. `CombatantBehavior` keeps the delegations to the `Combatant` and
`initiative`.[^combatant-behavior-rb]

`has_one :combatant, as: :combatable, touch: true` creates the `Combatant`
automatically on `before_create` if one is not already present.[^player-character-rb]
`accepts_nested_attributes_for :combatant` additionally lets callers build and
populate that `Combatant` up front, via a `combatant_attributes` hash — this
is how the [character-creation wizard](/ui/erb-bootstrap-views.md) writes
ability scores, `armor_class`, and `speed` in the same form submit that
creates the `PlayerCharacter`.[^player-character-rb]

# HP and leveling

Without a `max_hit_points_input` override, `max_hit_points` is **full HP for the
level** (`full_hit_points`): `hit_points_at_level_one` (`hit_die_value +
constitution_modifier`) plus `hit_die_value + constitution_modifier` for every
level above 1 — the maximum of the hit die at every level, no rolling, so it
is deterministic. The wizard's HP preview (`hpPreview` in `wizard_controller.js`)
mirrors the same formula. An override replaces the computed value. There is no `level_up!` method or `LevelUpService` in
the current codebase — level-up support was removed; `level` is set at
creation and not changed by application code today.

# Attacks and damage

In combat, a weapon attack runs through the pipeline as the Attack action
(see [combat-effect-pipeline.md](/architecture/combat-effect-pipeline.md)),
which reads these from the character:[^player-character-rb]

- `weapons`: the combatant's [weapon list](/models/weapon.md), at least one;
  one Attack option each.
- `weapon_attack_bonus(weapon)`: the weapon's `attack_bonus`, the sheet's final
  to-hit bonus (proficiency and Fighting Style: Archery already in it), plus
  any passive `attack_bonus` modifier a feature declares (none does).
- `armor_class`: the combatant's `armor_class`, the sheet's final AC
  (armor, shield, Dexterity and Fighting Style: Defense already in it), plus
  any passive `armor_class` modifier a feature declares (none does). The
  wizard's help texts say both are final values.
- `weapon_damage_roll(weapon)`: the weapon's dice plus `strength_modifier`
  (melee) or `dexterity_modifier` (ranged) plus passive `damage_bonus`
  modifiers (Fighting Style: Dueling's +2), as `"1d8 + 5"`. The damage type is
  the weapon's.
- `critical_hit_threshold`: the natural roll a weapon attack crits on.

Damage is taken by the participant (`Combat::Participant#take_damage`),
which reads the immunity/resistance/vulnerability delegated to `Combatant`
(see [combatant.md](/models/combatant.md)).

# Critical hit threshold and passives (Champion)

`critical_hit_threshold` scans unlocked `class_feature_unlocks` for
`effect_payload`s with `trigger: "always"`, `kind: "modifier"`, and
`modifier: "critical_hit_threshold"`, and takes the lowest declared value
(default 20 — i.e. only a natural 20 crits) — this is how the Champion
subclass's improved-critical passive is modeled, entirely through
`effect_payload` data with no Champion-specific code.[^player-character-rb]
Full trigger/`when` mechanics are documented in
[passive-effect-triggers.md](/architecture/passive-effect-triggers.md).

`passive_effect_payloads(trigger:)` lists them per trigger; the turn passives
(`turn_start`/`turn_end` `heal`/`damage` payloads whose `when` limits hold)
are applied by `Combat::Participant#apply_turn_passives!`, via
`Combat::EffectInstance.from_payload` + `Combat::EffectExecutor` directly —
bypassing `Combat::CombatAction`/`Combat::ActionRunner` entirely, since a
passive has no explicit actor intent to model.

# Class features

A class feature runs through
[the combat effect-execution pipeline](/architecture/combat-effect-pipeline.md)
via `Combat::CombatAction` + `Combat::ActionRunner`, built by
[Combat::TurnExecutor](/architecture/combat-simulator.md).

`spellcasting_ability` returns the ability name the character casts with: the
chosen subclass's spellcasting feature (`spellcasting_feature`) wins, falling
back to the class's `spellcasting_modifier` — so an Eldritch Knight gets
`"intelligence"` although Fighter has none, and non-casting subclasses get
`nil`. It is an ability *name*; `spellcasting_ability_modifier` is the numeric
modifier (raising when the character has no ability), and from it
`spell_save_dc` = `8 + proficiency_bonus + modifier` and `spell_attack_bonus` =
`proficiency_bonus + modifier`. The combat pipeline reads them for spell attacks
and `"dc": "spell"` saves — see
[combat-effect-pipeline.md](/architecture/combat-effect-pipeline.md).
`spell_slots` is `{ spell level => slots }` at the character's level (a new
Hash on every call, empty without a spellcasting feature): a participant
starts from it and spends its own.

# Cached class lookups

`feature_unlocks` (the highest unlock at or below the level of every
feature the character can see (`ClassFeature.visible_for?`), one query with each
feature's unlocks loaded, in a fixed order: by the id of each feature's first
unlock at or below the level; behind the simulator's actions and uses and every passive:
attack and AC modifiers, critical threshold, turn passives), the passive
payloads per trigger (`passive_effect_payloads`, frozen), each feature's action
payload at the level (`action_payload(feature)`, what the simulator offers every
turn), `combat_superiority`, `class_progression` (attacks
per action, proficiency bonus) and `spellcasting_feature` are cached on the
instance, keyed by what they depend on (`player_class_id`, `level`,
`martial_archetype_id`, `fighting_style_id`): changing one of those on the
same instance recomputes, and `#reload` clears the cache. The combat loop asks
for them on every attack, and [Combat::Simulator](/architecture/combat-simulator.md)
builds fresh instances per simulation. Rows edited in the database while an
instance is alive (unlocks, progressions) are not seen until `reload`.

Every attack reads the passives four times (attack and damage bonus, the
target's AC, the critical threshold), so caching them matters: phase 1.2 of the
DDD refactor worked each feature's effect out again on every read (~30,000
`ClassFeature#effect_payload_at` calls in 12 simulations) and made simulations
6–24% slower with no extra query; caching the passives, the action payloads and
`combat_superiority` brought them to 2–16% faster than before phase 1.2. A test
counts `effect_payload_at` calls across repeated reads.

Passives take one payload per feature, the one in force at the character's
level (`ClassFeature#effect_payload_at`), so a feature with a payload at two
levels applies once. `spells` loads in the order the spells were learned and
`feature_unlocks` by unlock id: the simulator's random picks follow those
lists, so a seed replays the same whatever the tables' physical order.
`effect_payloads` is each unlocked feature's effect at the level, cached too;
`combat_superiority` is the unlocked feature whose effect is a `resource_pool`
(the superiority dice), whose pool every maneuver (`ClassFeature#maneuver_of?`)
spends.

The maneuvers a Battle Master knows are `PlayerCharacterManeuver` rows (one per
maneuver, of the character's class), capped by the PHB 2014 "maneuvers known"
table, `KNOWN_MANEUVERS_BY_LEVEL` (`{ minimum level => maneuvers known }`: 3 at
level 3, 5 at 7, 7 at 10, 9 at 15; none below 3).

# Schema

| Field | Type | Description |
|-------|------|-------------|
| name | string | Character name |
| level | integer | Default 1; no in-app way to change it today |
| player_class_id | integer (FK) | → `player_classes` |

[^player-character-rb]: Source: `app/models/player_character.rb`

[^combatant-behavior-rb]: Source: `app/models/concerns/combatant_behavior.rb`
