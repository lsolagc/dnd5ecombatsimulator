---
type: Model
title: ClassFeatureUnlock
description: Per-level unlock/scaling row for a ClassFeature, and the bridge to the combat effect pipeline via the declarative effect_payload field.
resource: app/models/class_feature_unlock.rb
tags: [class, feature, combat, persistence, passive]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-12T00:00:00Z
verified: { by: human:lsolagc, at: 2026-10-11T21:06:51Z }
sources:
  - id: unlock-rb
    title: app/models/class_feature_unlock.rb
    resource: ../../app/models/class_feature_unlock.rb
  - id: concern-rb
    title: app/models/concerns/effect_payload_validation.rb
    resource: ../../app/models/concerns/effect_payload_validation.rb
  - id: issue-45
    title: "GitHub issue #45: status system (5e conditions, buffs and debuffs with duration)"
    resource: https://github.com/lsolagc/dnd5ecombatsimulator/issues/45
status: stable
---

# Overview

`ClassFeatureUnlock` `belongs_to :class_feature` and controls at which level
(1-20) a feature appears or scales — e.g. Action Surge grants 1 use at level
2 and 2 uses at level 17.[^unlock-rb] Per-level fields
(`action_type`, `recharge_type`, `resource_name`) **override** the parent
`ClassFeature`'s values when the rule changes at that level; `uses` /
`uses_formula` (e.g. `proficiency_bonus`, `wisdom_modifier`) express fixed vs.
variable resource pools.[^unlock-rb]

`effect_payload` (jsonb) is the field that connects this persisted model to
the [combat effect-execution pipeline](/architecture/combat-effect-pipeline.md):
it lets an unlocked feature describe an executable effect (`kind`, `roll`,
`target` — `self`, `enemy` or `ally`, the valid-target indicator — …) without pushing new logic into
[Combat::Simulator](/architecture/combat-simulator.md).[^unlock-rb]
`Combat::EffectResolver` reads this payload to build the runtime
`EffectInstance`.

**Inheritance.** An unlock without an `effect_payload` inherits the one before
it: the effect in force at a level is the payload of the highest unlock at or
below that level that has one (`ClassFeature#effect_payload_at(level)`; with no
level, as for a preset, the highest unlock's). `#action_payload_at` keeps it
only when the simulator can choose it as a turn action (heal or damage, no
`trigger`). The simulator, `Combat::EffectResolver`, gambit validation, the
gambits screen and the passives all read it, so a seed only repeats the payload
on the level where the effect changes (`db/seeds/templates/class.yml`).

Uses inherit the same way: those in force at a level are the `uses` (or, without
it, the `uses_formula`) of the highest unlock at or below it that has either
(`ClassFeature#uses_at(level)`, read by `Combat::FeatureBook#initial_uses`). `uses`
is a number from 1 up or, in a seed, `unlimited`: the writer `#uses=` stores that in
`unlimited_uses`, a number and unlimited replacing each other. So a level can make a
limited feature unlimited, and it is inherited like the number.

An unlock whose level has a voluntary effect or a `resource_pool` in force and no uses
is refused (`#declares_its_uses`, issue #59), unless the voluntary feature spends a pool
(`ClassFeature#spends_a_pool_at?`): [Feature resources](/models/feature-resources.md).

Beyond the active-use shape, `effect_payload` also carries an optional
`trigger` (`"always"`, `"turn_start"`, `"turn_end"`) and `when` map (its HP limits) —
this is how passive effects (Champion's improved critical, HP-threshold
heals/damage) are declared without a `CombatAction`. See
[passive-effect-triggers.md](/architecture/passive-effect-triggers.md) for
the full `trigger`/`when` contract, which `PlayerCharacter` reads directly
rather than through `Combat::EffectResolver`.

A Battle Master maneuver's payload also carries `applies_to: weapon_attack`
(and Distracting Strike `statuses: [ { kind: next_attack_advantage, ends:
source_turn_start } ]`), which `Combat::TurnExecutor` reads to run the
maneuver as a rider on a weapon attack and apply each item as a
[status](/ubiquitous-language.md) (`Combat::Status`) on the target it hits — see
[combat-simulator.md](/architecture/combat-simulator.md).
`statuses` replaced the single-string `debuff` (phase 3.4); each item has
exactly a `kind` (`Combat::Status::KINDS`) and an `ends`
(`Combat::Status::ENDS`: `source_turn_start`, `source_next_turn_end` or `source_turn_end`, see [combat-simulator.md](/architecture/combat-simulator.md) Statuses). Conditions and durations in
rounds stay with [issue #45](https://github.com/lsolagc/dnd5ecombatsimulator/issues/45).[^issue-45]

# Effect vocabulary

Each kind also says whether it is `voluntary`, that is, whether the player decides to
use it ([voluntary feature](/ubiquitous-language.md)); a test fails on a kind that does
not. `ClassFeatureUnlock.voluntary?(payload)` reads it: a payload with a `trigger` never
is. Voluntary: `heal`, `damage`, `extra_action`, `grants_activity`, `reroll` and the
monsters' `multiattack`.

Every `effect_payload` is validated against one table,
`ClassFeatureUnlock::EFFECT_KINDS` (enumerable, the base of a future wizard for
custom classes and monsters): a `kind` outside it, a required field missing, a
value it does not accept or a field it does not know is refused. The validator
lives in the concern `EffectPayloadValidation`
(`app/models/concerns/effect_payload_validation.rb`), included by
`ClassFeatureUnlock`, [Spell](/models/spell.md) and `MonsterFeature`
([Monster](/models/monster.md)), so all check the same table
(it stays here, as `ClassFeatureUnlock::EFFECT_KINDS`; a kind's `only` names the one model that takes it). A payload that is not an object is refused ("must be an object").[^concern-rb] Each field
names the values it accepts (`EffectPayloadValidation#value_problems`): `nil` any
value, an array one of its items, a class an instance of it, a range an integer
inside it (`count`: `1..`, `save.dc`: `1..30`), `[ range, word, ... ]` an integer
in the range or one of the words (`save.dc`: `[ 1..30, "spell" ]`), a hash a
nested object with exactly those fields, all required, and `[ hash ]` a list of
such objects; `[ [ word, ... ] ]` one of the words or a non-empty list of them
(`grants_activity.activity`). Nested objects
(`after`) and each object of a list (`statuses`, errors named `statuses[0].kind`)
are checked the same way. The engine reads a feature by this `kind`,
never by its name (phase 5.2 of the DDD refactor).[^unlock-rb]

| `kind` | Required | Optional | Read by |
|---|---|---|---|
| `heal` | `roll` (string), `target` (`self`\|`enemy`\|`ally`) | `trigger` (`turn_start`\|`turn_end`), `when`, `save` (`SAVE`: exactly `ability`, one of `AbilityScores::ABILITY_SCORE_COLUMNS`; `dc`, an integer 1–30 or `spell`; `on_success`, `half`\|`negate`) | the turn action pipeline; with a `trigger`, the passives |
| `damage` | `roll`, `target` | `damage_type`, `attack` (`melee_spell`\|`ranged_spell`: a weapon is a [Weapon](/models/weapon.md), not a payload), `range` (integer feet ≥ 1, required with `attack`), `save` (the same `SAVE`), `attack_bonus` (integer: a monster's final to-hit bonus; replaces the sheet's spell attack bonus in `EffectExecutor#roll_attack`; required with `attack` in a [MonsterFeature](/models/monster.md)), `applies_to` (`weapon_attack`), `statuses` (a list of `{ kind, ends }`: `kind` from `Combat::Status::KINDS`, `ends` from `Combat::Status::ENDS`), `trigger`, `when` | the same; `applies_to` makes a maneuver |
| `modifier` | `modifier` (`attack_bonus`\|`armor_class`\|`damage_bonus`\|`critical_hit_threshold`), `value` (integer) | `trigger` (`always`), `target` | the passives |
| `extra_action` | — | — | Action Surge: `FeatureBook#unlock_with`, `Gambit#action_surge?`; uses in `uses` |
| `grants_activity` | `activity` (one of `ClassFeatureUnlock::ACTIVITIES`, `weapon_attack`\|`disengage`\|`hide`, or a list of them: one at the actor's choice), `count` (integer ≥ 1), `as` (an [action cost](/ubiquitous-language.md): `action`\|`bonus_action`\|`reaction`) | `after.cast_with_action` (`cantrip`\|`any_spell`) | War Magic / Improved War Magic: `FeatureBook#weapon_attacks_after` (only `activity: weapon_attack` with an `after`); `as` is declared, not charged (issue #39). Nimble Escape (`[disengage, hide]`, no `after`) is read by nothing yet |
| `rider` | `event` (`weapon_hit`), `applies` (`disadvantage_on_next_save` only, the one `Combat::Status::KINDS` kind the engine applies on a hit; another would validate and do nothing), `against` (`own_spells`), `ends` (when the status ends, from `Combat::Status::ENDS`; Eldritch Strike: `source_next_turn_end`) | — | Eldritch Strike: `FeatureBook#rider` |
| `reroll` | `roll` (`saving_throw`), `when` (`failed`) | — | Indomitable: `FeatureBook#rerolls`, `Participant#rerolls_for`, every save in `EffectExecutor#apply_save`; uses in `uses` (since 2026-11-02; was `reroll_save`, features only, see [indomitable-spell-saves-impact.md](/architecture/indomitable-spell-saves-impact.md)) |
| `resource_pool` | — | — | Combat Superiority: `PlayerCharacter#combat_superiority`, `PlayerCharacterManeuver`; maneuvers with its `resource_name` spend its uses |
| `multiattack` | `attacks` (an array: the slugs of the monster's own weapons, in order, checked by `MonsterFeature`) | — | a [monster](/models/monster.md)'s turn: `Monster#attack_options`. `only: "MonsterFeature"` in the table: an unlock or a spell refuses it as an unknown kind (it would validate and do nothing) |
| `advantage` | `roll` (`weapon_attack`), `when` (`target_wounded`: the target is below its maximum HP) | — | a [monster](/models/monster.md)'s Blood Frenzy: `Monster#advantage_on_wounded?`. `only: "MonsterFeature"` too |

No feature declares a `modifier` of `attack_bonus` or `armor_class`: the
sheet's weapons hold the final to-hit bonus and the sheet the AC ([PlayerCharacter](/models/player-character.md)),
so Fighting Style: Archery and Defense have no `effect_payload` (still
choosable, informative only). Both values stay in the vocabulary, and the
engine still adds such a passive if one is declared.

Only `heal` and `damage` without a `trigger` are turn actions
(`#action_payload_at`); only a payload with a `trigger` is a passive. The last
seven kinds take no `trigger`, so they are neither. The rider names its moment
`event`, not `on`: YAML 1.1 reads a bare `on` as `true`.

**Persisted vs. executed** — the model defines *what* a feature is;
[the pipeline](/architecture/combat-effect-pipeline.md) defines *how* it runs
in an encounter. `CombatAction`, `EffectInstance`, executor results, and
`RollOutcome` are runtime-only and never persisted.[^unlock-rb]

# Schema

| Field | Type | Description |
|-------|------|-------------|
| class_feature_id | integer (FK) | → `class_features` |
| level | integer | 1-20 |
| action_type | enum | Optional override |
| recharge_type | enum | Optional override |
| uses | integer | Fixed uses from this level on, 1 or more (see Inheritance) |
| unlimited_uses | boolean | Unlimited from this level on; set by `uses: unlimited` |
| uses_formula | string | Variable-use formula, from this level on too |
| resource_name | string | Optional override |
| description | text | Level-specific description |
| notes | text | Optional |
| effect_payload | jsonb | Declarative executable effect, e.g. `{ "kind": "heal", "roll": "1d10 + fighter_level", "target": "self" }` |

Index: `index_class_feature_unlocks_on_class_feature_id_and_level` (unique).

[^unlock-rb]: Source: `app/models/class_feature_unlock.rb`

[^concern-rb]: Source: `app/models/concerns/effect_payload_validation.rb`

[^issue-45]: Source: GitHub issue #45: status system (5e conditions, buffs and debuffs with duration)
