---
type: Pipeline
title: Combat effect-execution pipeline (Combat::*)
description: The path every combat action takes in Combat::Simulator — the basic Attack action, class features and spells — through CombatAction, EffectResolver, EffectExecutor, ActionRunner, and the RollExpression roll layer.
resource: app/services/combat
tags: [combat, evolution]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-11-01T00:00:00Z
verified: { by: human:lsolagc, at: 2026-10-11T18:30:17Z }
sources:
  - id: combat-pipeline-rb
    title: app/services/combat/*.rb
    resource: ../../app/services/combat
status: stable
---

# Overview

The `Combat::*` pipeline is the path every combat action takes in
[Combat::Simulator](/architecture/combat-simulator.md), from the
basic Attack action every combatant has to class features and spells. An
action's **effect** is its atomic outcome: the Attack action's effect is
weapon damage on a hit, the same shape as a spell attack such as Fire Bolt.
The vocabulary (action, attack, effect) is defined in
[combat-action-language.md](/architecture/combat-action-language.md). Phase 1
(shipped March 2026) delivered a reusable contract for executing
class-feature effects — proven end-to-end with `Second Wind` — without
pushing new logic into the since-removed `EncounterService`.[^combat-pipeline-rb]

Delivered in this phase: the `CombatAction` → `EffectResolver` →
`EffectExecutor` pipeline (run via `Combat::ActionRunner`), the
`RollExpression`/`RollContext`/`RollOutcome` roll layer, and the
`effect_payload` JSONB field on `class_feature_unlocks` that lets a class
feature declare an executable effect declaratively.[^combat-pipeline-rb]

A later increment (September 2026) added a minimal `:spell` source_type
alongside `:class_feature` — see [spell.md](/models/spell.md) — proven
end-to-end the same way Second Wind was: through `Combat::ActionRunner` and
a cast that spends a real, enforced spell slot (`Combat::Participant#cast_spell`
since phase 3.3). It
is scoped to a single class (Fighter's Eldritch Knight): no spell lists,
upcasting, or control conditions.

Since October 2026 the basic **Attack action** runs through the pipeline too
(`source_type: :attack`, see below), so weapon attacks, spell attacks and
class-feature damage share one hit rule, one crit rule and one damage
application.

Out of scope so far: control conditions in the pipeline, the action economy
(action / bonus action / reaction / rider, see
[combat-action-language.md](/architecture/combat-action-language.md)), and
full transactional rest-based resource/recharge management (Action Surge,
Ki).[^combat-pipeline-rb] See
[combat-migration-strategy.md](/architecture/combat-migration-strategy.md)
for the phased plan that gets there.

# Contract

**1. Intent — `Combat::CombatAction`**
```ruby
action = Combat::CombatAction.new(
  source_type: :class_feature,
  source_id: feature.id,
  actor: fighter,
  targets: []
)
```

`source_type` is `:class_feature`, `:spell` or `:attack`; `source_id` the
`ClassFeature`'s or `Spell`'s id (nil for `:attack`); `actor` the participant
acting; `targets` an array (`Array(targets)`; empty for a self-targeted
effect); `context` a hash: an `:attack`'s `weapons`, the [Weapon](/models/weapon.md)s of
the action in order (one for a character's or a lone weapon, a multiattack's list).

**The Attack action — `source_type: :attack`.** `source_id` is nil: the
`EffectResolver` resolves one effect per weapon of `context[:weapons]` —
`kind: damage`, `roll: actor.weapon_damage_roll(weapon)`, the weapon's
`damage_type` and `attack_type` (`melee_weapon`\|`ranged_weapon`),
`attack_bonus: actor.weapon_attack_bonus(weapon)`, `target: enemy`. A character's roll
adds its ability modifier and passives; a [monster](/models/monster.md)'s is the stat
block's, as it is. A weapon's dice are validated on the `Weapon`, so a malformed die
never reaches `RollExpression`. `Combat::ActionRunner.attack(action:, next_target:,
advantage_against:, disadvantage_against:, attacks:)` makes the action's effects, in order, `attacks` times over (at
least once; a character has one effect, a monster `attacks_per_action` 1), by default `attacks_per_action` (Extra Attack; War Magic's bonus asks for 1), each
with advantage when `advantage_against.(target)` says so and disadvantage when `disadvantage_against.(target)` does
(both default to never); it returns every
`[target, result, advantage, disadvantage]` made. Before each one it calls `next_target`, so an attack that follows a
kill goes to another target and `nil` ends the action; the caller's block sees
each `(target, result, advantage, disadvantage)` before the next target is picked. The attack's log entry carries both
flags as they were asked, even when they cancel. Target
choice stays with the caller (the simulator's gambits, War Magic focus or
random pick); the pipeline only asks for "the next target".

**2. Resolution — `Combat::EffectResolver`** turns a `CombatAction` into one
or more atomic `Combat::EffectInstance` objects (only `heal` and `damage` execute today: the executor raises on any other kind).
By `source_type`: `:class_feature` reads the effect in force at the actor's
level (`ClassFeature#effect_payload_at`) and raises unless it is a heal or a
damage; `:spell` reads the `Spell`'s `effect_payload` as it is (no upcasting or
per-level scaling); `:attack` derives the weapon payload above; any other
`source_type` raises `ArgumentError`.

**3. Execution — `Combat::EffectExecutor`** applies an `EffectInstance` to
combat state and returns a `Result` carrying `kind`, `applied`, `amount` (after the
save, before the target's defenses and the max-HP cap of a heal, so not the HP
change; never negative), `hp_before`/`hp_after`, a `roll_outcome`, the `saving_throw` and the
`attack_roll` (each nil when the effect has none); no human-readable message
(removed 2026-10-17).[^combat-pipeline-rb]

**4. Orchestration — `Combat::ActionRunner`** runs resolver + executor for a
`CombatAction` in one call: `Combat::ActionRunner.call(action:)`.

**Rolls** are expressed via `RollExpression` (e.g. `"1d10 + fighter_level"`),
evaluated against a `RollContext` (actor, target, level, modifiers), and
produce a `RollOutcome` carrying the resolved expression, dice, individual
rolls, modifiers, and total — so combat log/UI/audit can show the full
breakdown instead of just a final number.[^combat-pipeline-rb] `dice` are the
terms as rolled and `rolls` one value per die (`"2d6 + 1d4"` →
`dice: ["2d6", "1d4"]`, `rolls: [3, 4, 2]`), from `Dice.roll`, whose
`Dice::RollResult#rolls` keeps each die. An expression is a sum of signed terms,
spaces and case ignored: dice (`NdM`), integers and variables, which
`RollContext` resolves against the actor: any `*_level` (and `level`) is its
level (single-class assumption), `<ability>_modifier` that ability's modifier,
`proficiency_bonus` its proficiency bonus, and any other variable 0; a `+`/`-`
term that is none of the three raises `ArgumentError`, but characters outside
that grammar are dropped silently (`"1d6*2"` reads as `1d6`).

# Data shape: `effect_payload`

`class_feature_unlocks.effect_payload` (jsonb) declares the effect an
`EffectResolver` turns into an `EffectInstance`. For a class feature the
resolver reads the effect in force at the actor's level
(`ClassFeature#effect_payload_at`: an unlock without a payload inherits the
one before it; see [class-feature-unlock.md](/models/class-feature-unlock.md)):

```json
{ "kind": "heal", "roll": "1d10 + fighter_level", "target": "self" }
```

`"target"` is the valid-target indicator: `"self"` (the actor), `"enemy"` (a
member of the opposing party) or `"ally"` (a member of the actor's own party,
actor included). The pipeline itself only distinguishes `self` from "the
`targets` it was handed"; it is `Combat::TurnExecutor` (`#random_target`) that enforces
`enemy`/`ally` when choosing the target.

Two more optional keys are read only by `Combat::TurnExecutor`, not by the
pipeline: `"applies_to": "weapon_attack"` (the effect rides on a weapon attack
instead of being an action of its own) and `"statuses": [ { "kind":
"next_attack_advantage", "ends": "source_turn_start" } ]` (statuses applied to
the target it hits, see [combat-simulator.md](/architecture/combat-simulator.md)).
`ActionRunner.call` / `EffectExecutor.call` accept `crit:` so an effect riding on
a critical weapon hit doubles its dice.

A **critical hit rolls twice the dice** (5e): `RollExpression#resolve(crit: true)`
passes `crit:` to `Dice.roll`, which rolls `2n` dice for an `nd` term (a critical
`1d10` rolls `2d10`, logged `dice: ["2d10"]` with both dice in `rolls`), never
doubling the flat modifiers. Until 2026-10-18 it rolled `n` dice and doubled their
sum: the same mean, twice the variance, and fewer draws, so every seed with a
critical attack roll plays differently from that roll on (see
[critical-hit-dice-impact.md](/architecture/critical-hit-dice-impact.md)).

Damage effects can also declare an `attack` (`melee_weapon`, `ranged_weapon`, `melee_spell`,
`ranged_spell`: `EffectInstance::ATTACK_TYPES`; a payload only the spell ones, with a `range`) (an
attack roll against the target's AC; a miss sets `applied: false` and deals 0; a
natural 20 always hits, a natural 1 always misses, otherwise total >= AC —
`Dice.hit?`; a critical hit doubles the dice via `RollExpression#resolve(crit:
true)`, as above, never the flat modifier). A spell attack rolls with
`PlayerCharacter#spell_attack_bonus` and crits on a natural 20; a weapon attack
rolls with the effect's `attack_bonus` (`#weapon_attack_bonus(weapon)`: the weapon's final bonus, Archery
included, + any passive `attack_bonus`) and crits at `#critical_hit_threshold` (19 for a Champion).
A payload's own `attack_bonus` (a monster's spell attack) replaces the sheet's
spell attack bonus. `advantage:`
on `EffectExecutor.call` rolls the d20 twice and keeps the higher, `disadvantage:` keeps the lower, and the two
together cancel into one straight d20, no extra die drawn (the rule of `Combat::SavingThrow`; issue #48):
`Dice::D20Roll#with_advantage`/`#with_disadvantage` roll one more d20 with the
same modifier and keep the better/worse total (equal naturals, equal totals), and
keep both dice in `rolls`. `#reroll_lower_die` is a reroll by the PHB (Advantage
and Disadvantage: a feature that rerolls a d20 rolled with advantage or
disadvantage rerolls only one of the dice): it rerolls the lower die and keeps
the higher, then keeps the lower of the two with disadvantage (the die that
counted was the lower) or the higher with advantage (the lower is the only one
that can improve); a single die is just rolled again. It
lives beside `Dice.d20`, not as a wrapper for any die, because in 5e advantage
and disadvantage only apply to d20 rolls (attacks, saves, ability checks). Damage is
applied with the **effect's** `damage_type` (the attacker's weapon), so the
target's resistance, immunity or vulnerability to *that* type applies.
`EffectExecutor::Result` carries the rolled `attack_roll` (an
`EffectExecutor::AttackRoll`: natural, total, armor_class, hit, crit; nil when
the effect made none) next to `saving_throw`.

Heal and damage effects can also declare a `save`, `{ "ability": "dexterity",
"dc": 13, "on_success": "half" }`, rolled by the target: `"dc"` is either a fixed
integer or `"spell"`, meaning the actor's `spell_save_dc`, and a success halves
the amount (`"half"`, rounded down), zeroes it (`"negate"`) or, with any other
`on_success`, leaves it whole (`EffectExecutor#apply_save`; `EFFECT_KINDS`
refuses on save any `on_success` but those two, and any `ability` or `dc` outside
the shape, in both unlocks and spells). The save is a `Combat::SavingThrow`: `d20 +
<ability>_modifier`, a success when the total reaches the DC, with no
saving-throw proficiency modeled (only the raw ability modifier); advantage and
disadvantage together cancel. **Rerolls** (since 2026-11-02): `EffectExecutor#apply_save`
is the one place they are decided, for any effect with a save (a feature, a
spell such as Fireball, a maneuver): it passes the target's
`Participant#rerolls_for(:saving_throw)` (the `reroll` unlocks with `roll:
saving_throw` and a use left, Indomitable) to `SavingThrow.new(rerolls:)`, which
uses each at most once, in order, while the save fails (`when: failed`), each
through `Dice::D20Roll#reroll_lower_die` (with Eldritch Strike's disadvantage,
one die is rerolled and the disadvantage stays); `rerolls_used` lists them and
`rerolled` says whether any was, and the target spends a use of each
(`Participant#spend_rerolls!`). Always used when the rule allows (when to save a
use is [issue #53](https://github.com/lsolagc/dnd5ecombatsimulator/issues/53)); a
reroll costs no reaction. The round_log does not record the save (neither before
nor now). Impact: [indomitable-spell-saves-impact.md](/architecture/indomitable-spell-saves-impact.md). Spell attack and save numbers
come from the spellcasting ability resolved by
`PlayerCharacter#spellcasting_ability`. Unsupported `attack` values are rejected
at `EffectInstance` construction.

This is the field that connects the persisted class-feature model (see
[models/class-feature-unlock.md](/models/class-feature-unlock.md)) to this
pipeline: a class feature's unlock row describes an executable effect
without new orchestrator logic.[^combat-pipeline-rb]

[^combat-pipeline-rb]: Source: `app/services/combat/*.rb`
