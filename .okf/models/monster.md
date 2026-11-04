---
type: Model
title: Monster
description: A creature from an SRD 5.1 stat block (name, challenge rating, size, creature type), the second kind of Combatant, with its actions and traits as MonsterFeatures in the effect vocabulary; seeded (the Goblin), not yet in combat.
resource: app/models/monster.rb
tags: [persistence, combat]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-11-03T00:00:00Z
sources:
  - id: monster-rb
    title: app/models/monster.rb
    resource: ../../app/models/monster.rb
  - id: monster-feature-rb
    title: app/models/monster_feature.rb
    resource: ../../app/models/monster_feature.rb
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

It is not in combat yet (epic Monster, G1): no `level`, no gambits
(`GambitOwner` is not included), no UI, and `SimulationBatch` loads only
`Combatant.player_characters`, so no batch can pick a monster.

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
random picks will follow it.

- A weapon attack is a `damage` with `attack: weapon` and the stat block's
  final values: `attack_bonus` (the to-hit bonus) and a `roll` with the
  modifier in it. The Goblin's Cimitarra: `{ kind: damage, attack: weapon,
  attack_bonus: 4, roll: "1d6 + 2", damage_type: slashing, target: enemy }`.
- Nimble Escape is a `grants_activity` of one of a list, with no `after`:
  `{ kind: grants_activity, activity: [disengage, hide], count: 1, as:
  bonus_action }`.

The engine reads neither yet (`attack_bonus`, `disengage`, `hide`): that is G2.

# Seed

`db/seeds/monsters/*.yml` (format in `db/seeds/templates/monster.yml`), loaded
by `SeedData.load_monster` after the characters; see
[dev-setup.md](/ops/dev-setup.md#seed-data).[^seed-data] Today only the Goblin
(SRD 5.1, CR 1/4).

[^monster-rb]: Source: `app/models/monster.rb`

[^monster-feature-rb]: Source: `app/models/monster_feature.rb`

[^seed-data]: Source: `lib/seed_data.rb`
