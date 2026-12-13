---
type: Guide
title: Feature resources
description: Read before adding or changing a class's features. How a class feature says what it spends (uses of its own, limited or not, or a shared pool), worked cases from classes not built yet (Lay on Hands, Ki, Divine Smite), and what the engine cannot run yet.
tags: [class, feature, combat]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-07T00:00:00Z
sources:
  - id: issue-59
    title: "GitHub issue #59: class features declare their uses"
    resource: https://github.com/lsolagc/dnd5ecombatsimulator/issues/59
  - id: feature-book-rb
    title: app/services/combat/feature_book.rb
    resource: ../../app/services/combat/feature_book.rb
  - id: player-character-rb
    title: app/models/player_character.rb
    resource: ../../app/models/player_character.rb
  - id: roll-expression-rb
    title: app/services/combat/roll_expression.rb
    resource: ../../app/services/combat/roll_expression.rb
status: draft
---

# The rule

Agreed on 2026-12-07 and checked when an unlock is saved (issue #59):[^issue-59] every
[voluntary feature](/ubiquitous-language.md) says what it spends, and every
resource pool says its size. The size is a number from 1 up, or unlimited.

| The feature spends | Declare | Example |
|---|---|---|
| uses only it spends | its own `uses` or `uses_formula` | Second Wind |
| a resource that several features spend | a `resource_pool` feature with the size; each spender has the pool's `resource_name` and no uses | Combat Superiority and its maneuvers |
| uses of its own, without a limit | `uses: unlimited` | War Magic |
| spell slots | not supported yet (refused without uses) | Divine Smite |

A pool's spender need not be an attack; the pool belongs to the same class and is in
force at the spender's level. An automatic feature declares nothing.

The check covers only the level of the unlock being saved. Editing or deleting an
unlock does not check the higher ones that inherited its uses: a screen that edits
features will have to. It also means a seed lists its unlocks in level order, a pool
before its spenders.

# Worked cases

None is built yet; each was discussed while refining issue #59.

- **Lay on Hands** (Paladin): a pool of 5 × level points, because two features
  spend it: healing HP, and curing a disease or poison for 5 points.
- **Ki** (Monk): a pool of one point per level, spent by Step of the Wind and
  others. Stillness of Mind costs no ki (PHB 2014): it is unlimited.
- **Divine Smite** (Paladin): spends spell slots.
- **Rage** (Barbarian): uses of its own, unlimited from level 20. The player
  decides to rage, so it needs an effect kind of its own: as a `modifier` it
  would always be on.

# What the engine cannot run yet

Most of these fail without an error. Solve each with the first feature that needs it.

| A feature that | What happens today |
|---|---|
| spends a pool and is not a maneuver | It is taken for a maneuver the character has not learned, so it is never offered.[^feature-book-rb] |
| spends the second pool of a character | Only the first pool is found, so the feature is unlimited.[^player-character-rb] |
| spends more than 1 point at a time | Each activation spends exactly 1. |
| has an unknown variable in its `uses_formula` | The variable counts as 0. Agreed for then: the variable is refused, and a formula gives at least 1 use. |
| has uses per turn or round (Sneak Attack) | `recharge_type` is ignored: the uses are per fight. |
| belongs to a monster and is limited (a breath that recharges, spells per day) | A `MonsterFeature` has no uses. |
| has a formula with a multiplication | Anything but `+` and `-` is dropped: `5 * actor_level` is worth 5.[^roll-expression-rb] |
| has a maximum that rolls dice | None does in the 5e rules, so an experiment's starting resources (#60) take the maximum as a fixed number: a dice formula would freeze one roll into the batch's `resource_limits` as its maximum. |

[^issue-59]: Source: GitHub issue #59: class features declare their uses
[^feature-book-rb]: Source: `app/services/combat/feature_book.rb`
[^player-character-rb]: Source: `app/models/player_character.rb`
[^roll-expression-rb]: Source: `app/services/combat/roll_expression.rb`
