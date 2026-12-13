---
type: Model
title: Monster
description: A creature from an SRD 5.1 stat block (name, challenge rating, size, creature type), the second kind of Combatant, with its actions and traits as MonsterFeatures in the effect vocabulary; seeded (the Goblin and the Sahuagin); fights in Combat::Simulator with the stat block's weapons or multiattacks, by its own gambits or at random, and in experiments, up to 20 copies of it.
resource: app/models/monster.rb
tags: [persistence, combat]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-08T00:00:00Z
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
`hit_dice` (#58) is its own column, the dice only (`"2d6"`, format `NdF`, required): the bonus is the
CON modifier per die, as in every SRD stat block (the Tarrasque's 33d20 + 330, CON 30, too).
`hit_points_range` is what they can roll ("2d6", CON 10: 2..12; never below 1) and
`roll_max_hit_points(rng)` rolls one maximum on the given generator, one `rand` per die; an
experiment can inform a maximum in that range or roll it for every copy
([simulation batch](/architecture/simulation-batches.md), Monster HP).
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
| `attacks_per_action` | 1 (a multiattack is a list of weapons, below) |
| `critical_hit_threshold` | 20 |
| `proficiency_bonus` | the Combatant's column |
| `spellcasting_feature`, `spells`, `spell_slots` | nil, none, none |
| `feature_unlocks`, `effect_payloads`, `passive_effect_payloads(trigger:)` | none: it has no class features, uses, rerolls or passives |
| `gambits` | its own ([Gambit](/models/gambit.md), through `GambitOwner`), since S3; none is a random pick |
| `attack_options` | one Attack option per multiattack, else one per weapon (`attack_features`) |
| `advantage_on_wounded?` | whether it has an `advantage` feature (Blood Frenzy); a character never does |

- **Turn options**: one `:attack` `Combat::ActionOption` per feature that is a
  weapon attack (`MonsterFeature#weapon_attack?`: `kind: damage` and `attack:
  weapon`), in `monster_features`' order, the option's `weapons` being that one
  feature (also the option's `monster_feature`). Any other feature (Nimble Escape) is ignored. The Goblin picks the
  Cimitarra or the Arco Curto with equal odds, against a random living enemy;
  a monster with no weapon does nothing on its turn.
- **Multiattack** (since S1): a monster with a `multiattack` feature
  (`MonsterFeature#multiattack?`) has one option per `multiattack` instead, its `weapons` the
  features its `attacks` name, in that order: it always uses one, never a weapon
  alone. Each attack draws its own living target, as a character's Extra Attack
  does, so one that follows a kill goes to whoever is left, and the turn ends when
  no enemy is. The Sahuagin has two: the Mordida, then the Lança or the Garras
  (with the Garras it hits for less, 7 against 9 on average: no seeded rule uses them). A weapon the list names and the monster no
  longer has raises `KeyError`, in the fight and on the experiment's screen: never
  fewer attacks in silence. At random, it draws one of its multiattacks.
- **Gambits** (since S3): a monster with an enabled rule follows its rules like a
  character ([Gambits](/architecture/combat-simulator.md#gambits-ffxii-style-turn-ai)),
  every copy of it the same ones. A rule's action is one of its `attack_features`. The
  Sahuagin's: 1. `Inimigo: HP < 100% → Mordida + Lança`, 2. `Inimigo: qualquer → Mordida
  + Lança`; the Goblin has none. Measured effect:
  [monster-gambits-impact.md](/architecture/monster-gambits-impact.md), weaker since
  [rules draw their target](/architecture/rng-streams-impact.md).
- **Blood Frenzy** (since S2): with an `advantage` feature, each of its attacks
  against a **wounded** target (`Combat::Participant#wounded?`: current HP below the
  maximum, by 1 or more) rolls with advantage. Checked at each attack, so the spear
  has it once the bite hurt that target; a target that starts the experiment below
  its maximum is wounded from the first turn, one healed back to it no longer is.
  Every weapon counts: the engine does not tell melee from ranged. The log's
  `advantage` is true, with no reason.
- **To hit and damage** are the stat block's final values: the d20 adds the
  payload's `attack_bonus`, the damage is its `roll` and `damage_type`, and no
  ability modifier is added to either (a critical hit, natural 20 only, doubles
  the dice).
- **Log**: each attack of a monster carries `weapon_slug` and `weapon_name`
  after `target_name`; a character's attack has neither key. A multiattack is one
  turn (`action: { type: :attack }`) with one entry of `results` per attack made.
- The features are loaded once per sheet; a turn or an attack queries
  nothing.[^monster-combat-test]

# In an experiment

The experiment's screen offers it apart from the characters, as "Goblin — CR 1/4"
(the CR as a fraction). Its card sets a quantity (1 to 20 identical copies, on one
side), the starting HP (1 to the stat block's), the AC and the defenses, for every
copy and for that experiment only; what it attacks with is read-only: "Armas", or
"Ataque múltiplo:" and only the multiattacks; so are its gambits (or "Ação aleatória"). In the fight and the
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
  attack_bonus"): there is no fallback to the ability scores. Only for a weapon
  attack, `MonsterFeature` also requires `target: enemy`, a `roll` of one die term
  and an optional number (`WEAPON_ROLL`: `"1d6"`, `"1d6 + 2"`, `"1d6 - 1"`) and,
  if it has a `save`, a `dc` that is a number (not `spell`). Plain on purpose, to
  be loosened when a monster needs it.
- A multiattack is `{ kind: multiattack, attacks: [bite, spear] }`: the slugs (not
  ids: it comes from the seed) of one or more weapon attacks **of the same
  monster**, in the order it attacks, repeats allowed (`[claw, claw]`); anything
  else is invalid. So in a seed it comes after its weapons. No other model takes
  this kind.
- Blood Frenzy is `{ kind: advantage, roll: weapon_attack, when: target_wounded }`,
  the only `roll` and `when` so far. No other model takes this kind.
- Nimble Escape is a `grants_activity` of one of a list, with no `after`:
  `{ kind: grants_activity, activity: [disengage, hide], count: 1, as:
  bonus_action }`.

The engine reads the weapons, the multiattack and the advantage (see In combat), not Nimble
Escape (`disengage`, `hide`).

# Seed

`db/seeds/monsters/*.yml` (format in `db/seeds/templates/monster.yml`), loaded
by `SeedData.load_monster` after the characters; see
[dev-setup.md](/ops/dev-setup.md#seed-data).[^seed-data] Today the Goblin
(SRD 5.1, CR 1/4) and the Sahuagin (SRD 5.1, CR 1/2), whose Limited
Amphibiousness, Shark Telepathy and swimming speed are left out, as is the spear in
one hand or thrown (the Lança is the two-handed one, 1d8). A seed has `hit_dice` (top-level key) and a
test checks that every seeded monster's `max_hit_points` is their average. The migration that added the
column filled it for the seeded monsters already in a database (`db:seed` never updates a monster).

[^monster-rb]: Source: `app/models/monster.rb`

[^monster-feature-rb]: Source: `app/models/monster_feature.rb`

[^monster-combat-test]: Source: `test/services/combat/monster_combat_test.rb`

[^seed-data]: Source: `lib/seed_data.rb`
