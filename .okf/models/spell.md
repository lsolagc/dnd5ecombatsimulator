---
type: Model
title: "Spellcasting subsystem: Spell, SpellSlotProgression, PlayerCharacterSpell"
description: Minimal spellcasting subsystem — a spell catalog, a per-ClassFeature spell slot progression table, and per-character prepared spells — built to support the Fighter's Eldritch Knight archetype, with the growth expected once full casters arrive.
resource: app/models/spell.rb
tags: [spell, class, feature, combat, persistence, progression]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-08T00:00:00Z
verified: { by: human:lsolagc, at: 2026-10-11T21:31:33Z }
sources:
  - id: spell-rb
    title: app/models/spell.rb
    resource: ../../app/models/spell.rb
  - id: spell-slot-progression-rb
    title: app/models/spell_slot_progression.rb
    resource: ../../app/models/spell_slot_progression.rb
  - id: player-character-spell-rb
    title: app/models/player_character_spell.rb
    resource: ../../app/models/player_character_spell.rb
  - id: effect-payload-validation
    title: app/models/concerns/effect_payload_validation.rb
    resource: ../../app/models/concerns/effect_payload_validation.rb
  - id: issue-47
    title: "GitHub issue #47: known vs. prepared spells, prepared ones picked per batch"
    resource: https://github.com/lsolagc/dnd5ecombatsimulator/issues/47
status: stable
---

# Overview

This is a deliberately minimal spellcasting subsystem, scoped to what the
Fighter's Eldritch Knight archetype needs — not a general-purpose engine for
the six other classes that carry a `spellcasting_modifier`
([PlayerClass](player-class.md)). There is no spell list per class, no
upcasting, and no "known vs. prepared" distinction for full casters.[^spell-rb]

`Spell` is a flat catalog (name, slug, level 0-9, school, description, an
optional `effect_payload`).[^spell-rb] A cantrip (`level.zero?`) has no
resource cost; a leveled spell consumes a slot when cast.

`SpellSlotProgression` is a per-level lookup table (cantrips known, spells
known, slots for spell levels 1-4) scoped to a **`ClassFeature`**, not a
`PlayerClass` — this is what lets a subclass like Eldritch Knight have its own
slot progression distinct from a full caster's, without changing
[ClassLevelProgression](class-level-progression.md), which stays
per-`PlayerClass`.[^spell-slot-progression-rb] `ClassFeature#grants_spellcasting`
(pre-existing) is how `PlayerCharacter#spellcasting_feature` finds the right
feature to read the table from.

`PlayerCharacterSpell` is a join recording which spells a character currently
has prepared — the stand-in for "encounter preparation" in an app with no
persisted encounter entity; a character's prepared list is just edited
directly.[^player-character-spell-rb]

**One page, three models.** The three models are documented together
because they are only referenced together: they form one subsystem. Split a
model into its own page once another page needs to link to it alone.

**Classes reach spellcasting through a class feature.** Every caster class
fits the project's model by getting a class feature that grants spellcasting
(`ClassFeature#grants_spellcasting`), at level 1 for a full caster, and
`SpellSlotProgression` stays scoped to that feature. The subsystem never
links to `PlayerClass` directly; the Eldritch Knight already works this way.

**Expected growth.** Full casters will need more than this minimal model:
slots up to 9th level (the table stops at `spell_slots_4`), the Warlock's
pact magic, the combined slot table of a multiclass caster, a spell list per
class, known vs. prepared spells, and upcasting. Caster classes are planned
late, since this is the heaviest refactor ahead.

**Known vs. prepared.** The simulator only needs the prepared spells, but
experiments need both: the sheet should hold the spells a character knows,
and each batch should pick which of them are prepared, the same way
`combatant_settings` already overrides a character in memory without
touching the sheet ([simulation batches](/architecture/simulation-batches.md)).
Otherwise trying another selection means editing the sheet between batches or
keeping several copies of one character. It waits for the first class that
prepares spells, choosing from a larger list which are available, whether a
full or a half caster (PHB 2014: Cleric, Druid, Paladin, Wizard). Having spell
slots is not enough: the Eldritch Knight knows a fixed number of spells, all
always available. Planned in
[issue #47](https://github.com/lsolagc/dnd5ecombatsimulator/issues/47).[^issue-47]

# Casting a spell

`Combat::Participant#cast_spell(spell, targets:)` (on `PlayerCharacter`, by
slug, until phase 3.3) builds a `Combat::CombatAction`
and runs it through `Combat::ActionRunner`, like a class feature,[^spell-rb] but
goes through a real, enforced resource:

1. The simulator only offers the spells in the character's `spells`.
2. If `spell.level.positive?`, decrements the participant's
   `available_spell_slots[spell.level]` — raising if none remain. They start
   from `PlayerCharacter#spell_slots`, a new Hash on every call built from the
   matching `SpellSlotProgression` row for the character's level; the sheet's
   own are never spent.
3. Builds a `Combat::CombatAction` with `source_type: :spell` and runs it
   through `Combat::ActionRunner`, exactly like a class feature.

`Combat::EffectResolver` reads `Spell#effect_payload` directly for `:spell`
actions — no per-level unlock lookup, since a spell's effect doesn't scale
with caster level in this minimal model.

**Attack and save.** A spell's payload may carry `"attack": "spell"` (the caster
rolls d20 + `PlayerCharacter#spell_attack_bonus` against the target's AC; a miss
deals nothing, a natural 20 always hits and doubles the damage dice, a natural 1
always misses) or a `save` whose `dc` is
`"spell"` (the caster's `spell_save_dc`, `8 + proficiency + spellcasting-ability
modifier`) — see [combat-effect-pipeline.md](/architecture/combat-effect-pipeline.md).
The seeded catalog follows the 5e text: Fire Bolt, Ray of Frost, Chromatic Orb
and Scorching Ray are spell attacks; Fireball is a DEX save for half. Scorching
Ray is one all-or-nothing 6d6 attack (RAW: three 2d6 rays), and Shield/Stoneskin
have no payload yet.

**Validated payload.** `Spell` includes the `EffectPayloadValidation` concern,
so a present `effect_payload` must fit
[ClassFeatureUnlock](/models/class-feature-unlock.md)'s effect vocabulary like
an unlock's: a `save` is exactly `ability`, `dc` (an integer 1–30 or `"spell"`)
and `on_success` (`half` or `negate`), so a typo such as `"halff"` is refused
on save instead of silently dealing full damage.[^spell-rb][^effect-payload-validation]

`Combat::Participant#action_options` offers castable spells as `:cast_spell`
actions, run by `Combat::TurnExecutor` (see [combat-simulator.md](/architecture/combat-simulator.md));
its round log carries an `attack_roll` (`natural`, `total`, `armor_class`, `hit`,
`crit`) on results of spell-attack effects.

# Schema

**spells**

| Field | Type | Description |
|-------|------|--------------|
| name | string | e.g. `Fire Bolt` |
| slug | string | Globally unique |
| level | integer | 0 (cantrip) - 9 |
| school | string | Free-form (e.g. `evocation`, `abjuration`) |
| description | text | Flavor/rules text |
| notes | text | Optional; used to flag simplifications (e.g. an AoE spell modeled as single-target) |
| effect_payload | jsonb | Same shape as `class_feature_unlocks.effect_payload`, validated when present against the same `EFFECT_KINDS` (`EffectPayloadValidation`); optional |

**spell_slot_progressions**

| Field | Type | Description |
|-------|------|--------------|
| class_feature_id | integer (FK) | → `class_features`, the spellcasting-granting feature |
| level | integer | 1-20, unique per `class_feature_id` |
| cantrips_known | integer | |
| spells_known | integer | |
| spell_slots_1..4 | integer | Slots available per spell level (1st-4th) |

**player_character_spells**

| Field | Type | Description |
|-------|------|--------------|
| player_character_id | integer (FK) | |
| spell_id | integer (FK) | Unique per `player_character_id` |

[^spell-rb]: Source: `app/models/spell.rb`

[^spell-slot-progression-rb]: Source: `app/models/spell_slot_progression.rb`

[^player-character-spell-rb]: Source: `app/models/player_character_spell.rb`

[^effect-payload-validation]: Source: `app/models/concerns/effect_payload_validation.rb`

[^issue-47]: Source: GitHub issue #47: known vs. prepared spells, prepared ones picked per batch
