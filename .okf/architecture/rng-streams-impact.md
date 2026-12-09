---
type: Report
title: Independent dice and choices, and gambits that draw their target — mechanics impact report
description: The dice and the choices of a fight no longer run the same sequence of numbers, and a gambit draws its target among those who fit instead of taking the first in initiative; the proof, the measured effect and the residual risks.
tags: [combat, gambits]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-08T00:00:00Z
sources:
  - id: issue-40
    title: "GitHub issue #40: RNG streams and the gambit \"qualquer\" drawing its target"
    resource: https://github.com/lsolagc/dnd5ecombatsimulator/issues/40
  - id: simulator-test
    title: test/services/combat/simulator_test.rb
    resource: ../../test/services/combat/simulator_test.rb
  - id: policy-test
    title: test/services/combat/gambit_policy_test.rb
    resource: ../../test/services/combat/gambit_policy_test.rb
status: draft
---

# Context

[Issue #40](https://github.com/lsolagc/dnd5ecombatsimulator/issues/40) found two problems.[^issue-40] The dice and
the random choices had the same seed, so they ran the same sequence of numbers. And a gambit whose condition fit
several targets took the first in initiative order, so a high initiative got its owner attacked first.

# Mechanical change

- The choices take a seed of their own, derived from the fight's ([two streams](/architecture/combat-simulator.md#two-streams)).
- A rule draws its target among the living who fit its condition, again for each attack. `lowest_hp` and
  `highest_hp` still take the minimum or maximum, ties by initiative order, and so do the fallbacks (War Magic's
  target, or an attack the rule no longer finds a target for).
- Every seed plays a different fight than before, unless no choice in it is random.

# Evidence

- **The bias.** Seeds 0–19999, on the generators alone: with the first d20 a 1, the first pick between two options
  was the first one 81% of the time; with a 2, 18%. With the derived seed, 50% and 48%. A test guards
  it.[^simulator-test]
- **The draw.** Tests check, per condition, that everyone who fits is drawn, nobody else is, and the same RNG draws
  the same.[^policy-test] Sharing the seed again, taking the first, drawing unseeded or drawing from the dice: each
  made tests fail.
- **The dice are untouched.** The golden file of the gambit-driven composition (`mestre-cavaleiro-vs-campeao-gambits`)
  is byte-identical; the other eight were re-recorded.

# Observed impact

Win rate of the first side, seeds 1–1000. The trio is Campeão, Mestre de Batalha and Cavaleiro Arcano at level 3.

| Fight | Before | After |
|---|---|---|
| Campeão x Mestre de Batalha, at random | 93.7% | 95.3% |
| Cavaleiro Arcano x Campeão, at random | 18.7% | 18.6% |
| `defesas`, at random | 86.5% | 87.6% |
| Trio by `Inimigo: qualquer → Ataque` x 4 Sahuagins | 87.9% | 69.3% |
| Trio by `Inimigo: qualquer → Ataque` x 5 Sahuagins | 36.0% | 14.1% |
| Trio by `Inimigo: menor HP → Ataque` x 5 Sahuagins | 36.0% | 40.2% |

- **The bias did not show in the win rates.** The three fights at random moved within the noise (margin of about 2
  points each).
- **`qualquer` is much weaker against a group.** It used to concentrate every attack on one enemy, exactly like
  `menor HP` against identical copies. It now spreads them, which costs the trio about 20 points. `menor HP` is the
  rule that concentrates.
- **A group of Sahuagins is a little weaker**, about 4 points: their first rule keeps them on the wounded, but no longer
  on the same one ([monster gambits](/architecture/monster-gambits-impact.md)).

# Residual risks

- An experiment's saved seed no longer replays the fight it recorded.
- The dice still roll on Ruby's global generator: anything else in the process that rolled on it during a fight would
  change it. Each worker process runs one fight at a time.

[^issue-40]: Source: GitHub issue #40: RNG streams and the gambit "qualquer" drawing its target

[^simulator-test]: Source: `test/services/combat/simulator_test.rb`

[^policy-test]: Source: `test/services/combat/gambit_policy_test.rb`
