---
type: Runbook
title: Combat regression safety net
description: Golden files, query ceiling and time benchmark that prove a Combat::Simulator refactor changes neither behavior nor performance; how to run, regenerate and read the baseline.
tags: [testing, performance, combat]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-11-01T00:00:00Z
sources:
  - id: compositions
    title: lib/combat_regression.rb
    resource: ../../lib/combat_regression.rb
  - id: test
    title: test/services/combat_regression_test.rb
    resource: ../../test/services/combat_regression_test.rb
  - id: tasks
    title: lib/tasks/combat_regression.rake
    resource: ../../lib/tasks/combat_regression.rake
status: draft
---

# Overview

Phase 0 of the DDD refactor of the combat simulator (then `CombatSimulatorService`, since phase 3.5
[Combat::Simulator](/architecture/combat-simulator.md), `Combat::GambitPolicy` and `Combat::TurnExecutor`):
three checks over the same compositions, defined once in `CombatRegression::COMPOSITIONS`, on the
content of `db/seeds` (Campeão, Cavaleiro Arcano, Mestre de Batalha, the Goblin and the Sahuagin, levels and choices adjusted per
composition, every change rolled back). Nine compositions × seeds 1–12 = 108 simulations: 1v1 and 2v1,
random and gambit-driven, one cut at `max_rounds: 2`, one (`defesas`) that gives the characters
resistances, an immunity and a vulnerability, which no seed character has, and three against a
[monster](/models/monster.md) (`campeao-vs-goblin`, random; `campeao-vs-sahuagin` and `campeao-mestre-vs-sahuagin`, by its gambits).[^compositions] Each
entry names a seed character or monster (a monster as it is; distinct within its composition) and may change only its
`level`, add `spells` to the seed's, replace its known `maneuvers`, give it `gambits` (in `add_rule!`'s
shorthand: target enemy, condition any and Ataque unless given) and set its `defenses`
(`CombatRegression.prepare!`).

- **Golden files** (`test/fixtures/files/combat_regression/<composition>.yml`): the whole result of
  every seed, compared byte for byte. YAML keeps symbols apart from strings; record ids (which change
  between runs) become the character's name or the feature's or spell's slug. The test also fails if
  the set stops covering a critical hit, a maneuver rider (also on a crit), Distracting Strike's
  advantage, a spell turn, War Magic's bonus attack, Action Surge at random and by gambit, a Second
  Wind heal, a gambit entry, an idle entry, both outcomes, Eldritch Strike's disadvantage on a save
  (counted by a spy on `Combat::ActionRunner.call`), an attack with each of the Goblin's two weapons, the Sahuagin's multiattack, Blood Frenzy and rule at the wounded, and
  a hit with one, and damage halved by a resistance, blocked by an
  immunity and doubled by a vulnerability (read off the log: damage rolled against HP lost).[^test]
- **Query ceiling** (`queries.yml`): per composition, the most queries any seed runs (schema lookups
  aside) must stay within the baseline + 10%. In the suite: query counts are deterministic.[^test]
- **Time benchmark** (`benchmark.yml`, outside the suite): median ms per simulation over 40 rounds
  that take turns over the compositions, in one process, test environment, seeds loaded in a
  transaction that rolls back. Each round also times a yardstick (30 `SELECT 1` and a fixed Marshal
  round trip); the check compares the **relative** time (ms ÷ yardstick), which cancels the machine's
  own drift: absolute ms moved ±25% between runs of unchanged code on WSL, the relative time ±6%.
  Unchanged code still moves up to ~7.5% between runs in Docker, so one run over the baseline + 10%
  triggers a second, fresh measurement, and the task exits 1 only when that one is over too; a
  slowdown of ~12% was caught. The hard performance gate is the query ceiling above; the time
  benchmark is the alarm for slowdowns that add no queries. The
  yardstick does **not** cancel a change of environment or entry point: unchanged code measured +40%
  on the host (no YJIT) against the Docker + YJIT baseline, and +18% under `bin/rails runner` against
  the rake task. So the task aborts when the docker flag, Ruby build or CPU differ from the
  baseline's, and comparisons go only through `combat_regression:benchmark`.[^tasks]

# Steps

```bash
docker compose exec app bin/rails test test/services/combat_regression_test.rb   # golden + queries (also part of bin/rails test)
docker compose exec app bin/rails combat_regression:regenerate                   # rewrite goldens and queries.yml from the current code
docker compose exec -e RAILS_ENV=test app bin/rails combat_regression:benchmark  # compare with benchmark.yml (RUNS=n to change the 40 rounds)
docker compose exec -e RAILS_ENV=test -e RECORD=1 app bin/rails combat_regression:benchmark  # record a new baseline
```

On the host, wrap them in `bash -ic '…'` (test DB credentials). Regenerate only on purpose (a change
that is meant to alter combat) and review the diff; on unchanged code it is a no-op. Record the
benchmark baseline on the machine that compares, right before the refactor; `benchmark.yml` keeps
the machine and versions it was recorded on.

A change meant to touch only the result's shape, not the combat, regenerates the goldens and proves
it: load the old ones from git (`git show HEAD:<path>`, `YAML.unsafe_load`), drop the removed keys,
drop the added ones from the new, and compare every seed. Phase 2.1 (2026-10-17) did so: without
`message` (recursively) and the top-level `gambits` on the old side and `initiative` on the new, all
six compositions were identical, which also shows recording the initiative rolls drew nothing extra.

# Determinism

The order of three lists decides what a seed picks: the character's spells, the class feature
unlocks and a monster's features. The first two load in a fixed order since phase 1.2 (`PlayerCharacter#spells` in the order learned,
`#feature_unlocks` by unlock id), as does `Monster#monster_features` (by id), so a seed replays the same whatever the tables' physical order; a
test reorders the rows and checks it. Before that they loaded with no `ORDER BY` (the spells through a
hash join on a table `SeedData` updates in place), and the harness had to pin the order itself.

# Baseline (2026-12-07 UTC)

Docker Desktop on WSL2 (Linux 6.18.58), AMD Ryzen 7 2700 (16 threads), Ruby 3.4.2 + YJIT, Rails 8.0.2,
Postgres 16.15, 40 rounds. Re-record it (`RECORD=1`) whenever a composition is added (the task counts one
with no base as over), or the kernel or Docker changes: a WSL kernel update alone moved absolute times by ~18%.

| Composition | ms/sim | relative | queries/sim (max) |
|---|---|---|---|
| campeao-vs-mestre | 32.59 | 1.008 | 29 |
| mestre-cavaleiro-vs-campeao-gambits | 49.46 | 1.553 | 43 |
| cavaleiro-vs-campeao | 33.13 | 1.030 | 27 |
| campeao-cavaleiro-vs-mestre | 45.48 | 1.456 | 41 |
| defesas | 58.85 | 1.818 | 46 |
| mestre-vs-cavaleiro-curto | 27.49 | 0.859 | 28 |
| campeao-vs-goblin | 13.49 | 0.423 | 14 |
| campeao-vs-sahuagin | 17.30 | 0.532 | 16 |
| campeao-mestre-vs-sahuagin | 26.68 | 0.814 | 29 |

Indomitable runs on real content since 2026-11-02: Fireball against the Campeão (9) and the Mestre de Batalha (15) in `cavaleiro-vs-campeao` and `campeao-cavaleiro-vs-mestre` (see [indomitable-spell-saves-impact.md](/architecture/indomitable-spell-saves-impact.md)); the coverage check does not count it (the log does not record saves).

[^compositions]: Source: `lib/combat_regression.rb`
[^test]: Source: `test/services/combat_regression_test.rb`
[^tasks]: Source: `lib/tasks/combat_regression.rake`
