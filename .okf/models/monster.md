---
type: Model
title: Monster
description: A creature from an SRD 5.1 stat block (name, challenge rating, size, creature type), the second kind of Combatant, with its actions and traits as MonsterFeatures in the effect vocabulary; seeded (the Goblin); fights in Combat::Simulator with the stat block's weapons, and in experiments, up to 20 copies of it.
resource: app/models/monster.rb
tags: [persistence, combat]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-06T00:00:00Z
sources:
  - id: monster-rb
    title: app/models/monster.rb
    resource: ../../app/models/monster.rb
  - id: monster-feature-rb
    title: app/models/monster_feature.rb
    resource: ../../app/models/monster_feature.rb
  - id: monster-combat-test
    title: test/services/combat/monster_combat_test.rb
    resource: ../../test/services/combat/monster_combat_test.rb
  - id: seed-data
    title: lib/seed_data.rb
    resource: ../../lib/seed_data.rb
status: draft
---

# Overview

`Monster` is the second `combatable` of [Combatant](/models/combatant.md)
(`delegated_type :combatable, types: %w[ PlayerCharacter Monster ]`), built
like [PlayerCharacter](/models/player-character.md): `has_one :combatant, as:
:combatable`, `accepts_nested_attributes_for :combatant`, `AbilityScores` and
`CombatantBehavior` (`behave_as_combatant`, `delegate_ability_scores_to
:combatant`), and a `before_create` that builds an empty Combatant when none was
given.[^monster-rb] Its ability scores, AC, `max_hit_points` (the stat block's
average, fixed), speed, proficiency bonus and defenses are Combatant columns.
The Combatant's basic-attack columns (`attack_bonus`, `damage_dice`,
`damage_type`) stay at their defaults: a monster's attacks are its features.

It fights in [Combat::Simulator](/architecture/combat-simulator.md) since the
Monster epic's G2 (see In combat), and in an experiment
([simulation batch](/architecture/simulation-batches.md)) since G3 (see In an
experiment). No screen creates or edits one (issue #55): they come from the seeds.

# In combat

A monster is a sheet like any other, read by `Combat::Participant` and
`Combat::FeatureBook` as a character is; these are its answers to what
they read of a sheet.[^monster-rb]

| Reading | Monster's answer |
|---|---|
| `level` | 1 (a monster has no level) |
| `attacks_per_action` | 1 (Multiattack is S1) |
| `critical_hit_threshold` | 20 |
| `proficiency_bonus` | the Combatant's column |
| `spellcasting_feature`, `spells`, `spell_slots` | nil, none, none |
| `feature_unlocks`, `effect_payloads`, `passive_effect_payloads(trigger:)` | none: it has no class features, uses, rerolls or passives |
| `gambits` | none, until S3: it always picks at random |
| `attack_options` | one Attack option per weapon |

- **Turn options**: one `:attack` `Combat::ActionOption` per feature that is a
  weapon attack (`MonsterFeature#weapon_attack?`: `kind: damage` and `attack:
  weapon`), in `monster_features`' order, the option's `weapon` being the
  feature. Any other feature (Nimble Escape) is ignored. The Goblin picks the
  Cimitarra or the Arco Curto with equal odds, against a random living enemy;
  a monster with no weapon does nothing on its turn.
- **To hit and damage** are the stat block's final values: the d20 adds the
  payload's `attack_bonus`, the damage is its `roll` and `damage_type`, and no
  ability modifier is added to either (a critical hit, natural 20 only, doubles
  the dice).
- **Log**: each attack of a monster carries `weapon_slug` and `weapon_name`
  after `target_name`; a character's attack has neither key.
- The features are loaded once per sheet; a turn or an attack queries
  nothing.[^monster-combat-test]

# In an experiment

The experiment's screen offers it apart from the characters, as "Goblin — CR 1/4"
(the CR as a fraction). Its card sets a quantity (1 to 20 identical copies, on one
side), the starting HP (1 to the stat block's), the AC and the defenses, for every
copy and for that experiment only; its weapons are read-only. In the fight and the
log the copies are "Goblin 1" (`"7-1"`), "Goblin 2"…; one alone is "Goblin", with
the Integer combatant id.

# Schema

| Field | Type | Description |
|-------|------|-------------|
| name | string | Required, unique (index) |
| challenge_rating | decimal(6,3) | Required, a number (text such as `"1/4"` is rejected, not cast) and one of `Monster::CHALLENGE_RATINGS`: 0, 0.125, 0.25, 0.5, 1–30 |
| size | integer enum | Required: `tiny small medium large huge gargantuan` (ordered) |
| creature_type | integer enum | Required, the 14 categories of the 2014 rules: `aberration beast celestial construct dragon elemental fey fiend giant humanoid monstrosity ooze plant undead`. Not `type` (reserved by STI). No subtype ("goblinoid") |

Both enums use `validate: true`: an unknown value is a validation error, not an
`ArgumentError`. No XP, hit dice, skills, senses or languages.

# Features

`MonsterFeature` (`monster_id`, `name`, `slug` unique per monster,
`effect_payload` jsonb, required) is one action or trait of the stat block. Its
payload is validated by `EffectPayloadValidation` against the same table as
class features and spells, `ClassFeatureUnlock::EFFECT_KINDS` (see
[ClassFeatureUnlock](/models/class-feature-unlock.md#effect-vocabulary)).[^monster-feature-rb]
`Monster#monster_features` is ordered by id, the seed's order: the simulator's
random picks follow it.

- A weapon attack is a `damage` with `attack: weapon` and the stat block's
  final values: `attack_bonus` (the to-hit bonus) and a `roll` with the
  modifier in it. The Goblin's Cimitarra: `{ kind: damage, attack: weapon,
  attack_bonus: 4, roll: "1d6 + 2", damage_type: slashing, target: enemy }`.
  A `MonsterFeature` with `attack` and no `attack_bonus` is invalid ("is missing
  attack_bonus"): there is no fallback to the ability scores.
- Nimble Escape is a `grants_activity` of one of a list, with no `after`:
  `{ kind: grants_activity, activity: [disengage, hide], count: 1, as:
  bonus_action }`.

The engine reads the first (see In combat), not the second (`disengage`, `hide`).

# Seed

`db/seeds/monsters/*.yml` (format in `db/seeds/templates/monster.yml`), loaded
by `SeedData.load_monster` after the characters; see
[dev-setup.md](/ops/dev-setup.md#seed-data).[^seed-data] Today only the Goblin
(SRD 5.1, CR 1/4).

[^monster-rb]: Source: `app/models/monster.rb`

[^monster-feature-rb]: Source: `app/models/monster_feature.rb`

[^monster-combat-test]: Source: `test/services/combat/monster_combat_test.rb`

[^seed-data]: Source: `lib/seed_data.rb`
