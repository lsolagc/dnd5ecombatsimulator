---
type: Model
title: Weapon
description: One weapon of a Combatant's list (a character's or a monster's) — melee or ranged, range in feet, to-hit bonus, damage dice and type; each is one Attack option in combat.
resource: app/models/weapon.rb
tags: [combat, persistence]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-20T00:00:00Z
sources:
  - id: weapon-rb
    title: app/models/weapon.rb
    resource: ../../app/models/weapon.rb
  - id: issue-84
    title: "Issue #84: armas numa lista no Combatant"
    resource: https://github.com/lsolagc/dnd5ecombatsimulator/issues/84
status: stable
---

# Overview

`Weapon` belongs to a [Combatant](/models/combatant.md): one list for both kinds of sheet, so a
character and a monster attack the same way.[^weapon-rb][^issue-84] `Combatant#weapons` is ordered by
id, the order the weapons were added: the simulator's random picks follow it.

| Field | Type | Description |
|-------|------|-------------|
| combatant_id | FK | Required, deleted with the combatant |
| name / slug | string | Required; the slug (from the name when blank) is unique per combatant: a multiattack and the seeds name a weapon by it |
| attack_type | integer enum | `melee_weapon` (0, default) / `ranged_weapon` (1) |
| range | integer | Feet, default 5, above 0. The form takes it in squares (`range_in_squares`, 1 square = 5 ft) |
| attack_bonus | integer | The final to-hit bonus, proficiency and fighting style included (Archery too) |
| damage_dice | string | A character's: the dice only (`1d8`); a monster's: the stat block's final damage (`1d6 + 2`). Format `NdM` with an optional number |
| damage_type | string | Default `bludgeoning`, one of the damage types |

# In combat

The sheet answers what the engine needs from a weapon:

- `weapon_attack_bonus(weapon)`: a character adds any passive `attack_bonus` modifier to the
  weapon's (no seeded feature declares one); a monster's is the weapon's.
- `weapon_damage_roll(weapon)`: a character adds Strength (melee) or Dexterity (ranged) plus any
  passive `damage_bonus` modifier to the dice, as `"1d8 + 3"`; a monster's is the weapon's `damage_dice`. Finesse and thrown weapons are not
  modelled (#85).

A character has one Attack option per weapon. An action with Extra Attack makes every attack with
the one weapon drawn for the action. An Attack with no named weapon (the
gambit's plain `Ataque`, War Magic's bonus attack) draws one of the sheet's weapons on the
simulation's RNG. A sheet with a single weapon draws nothing, so its seeds replay as before the
list existed. Each attack's log entry carries `weapon_slug` and `weapon_name`, a character's as a
monster's. A gambit's `Ataque` may name one of its owner's weapons (`weapon_id`, nulled if the
weapon is deleted); see [Gambit](/models/gambit.md).

A character needs at least one weapon (the form adds and removes them; the last one cannot go).
An experiment does not adjust weapons: the card shows them read-only, from the sheet.

Range and attack type are stored but not yet read: positioning comes with #79.

[^weapon-rb]: Source: `app/models/weapon.rb`
[^issue-84]: Source: issue #84
