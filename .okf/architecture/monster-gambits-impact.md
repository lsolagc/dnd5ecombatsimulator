---
type: Report
title: Monster gambits — mechanics impact report
description: What the Sahuagin's gambits (epic Monster, S3) changed in combat, the proof on the golden files, the measured effect of a group on the three seed characters, and the finding that its rule at the wounded changes nothing on its own.
tags: [combat, gambits]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-07T00:00:00Z
status: draft
---

# Mechanical change

The Sahuagin follows two [gambits](/models/gambit.md) instead of acting at random: 1. `Inimigo: HP < 100%
→ Mordida + Lança`, 2. `Inimigo: qualquer → Mordida + Lança` (see [Monster](/models/monster.md)). It makes
the same attacks as before; only the **target** changes. At random each attack of each copy drew a living
enemy; now every copy aims at the first in initiative (the first wounded, rule 1), so a group
concentrates on one enemy until it falls. The Goblin has no rules and is unchanged.

# Proof

- **1v1 is the same fight.** Golden file `campeao-vs-sahuagin`, seeds 1–12: the only lines that changed are
  the 17 `gambit` entries (`aleatório` became the rule). Every roll and HP is identical.
- The other seven golden files (characters only, and the Goblin's) are byte-identical.

# Observed impact

N Sahuagins against Campeão (level 5), Cavaleiro Arcano and Mestre de Batalha (level 3), who act at random;
seeds 1–500 in each cell. "Before" is the play before S3: always bite and spear, random targets.

| Sahuagins | Wins before | Wins with the rules | First character down, before | with the rules |
|---|---|---|---|---|
| 5 | 20 (4.0%) | 123 (24.6%) | 172 fights, round 3.6 | 433 fights, round 2.4 |
| 6 | 163 (32.6%) | 361 (72.2%) | 341 fights, round 3.5 | 493 fights, round 2.2 |
| 7 | 363 (72.6%) | 475 (95.0%) | 464 fights, round 3.3 | 499 fights, round 1.8 |

The 95% margin of each win rate is about 4 points, so the gain is far outside the noise: focused fire is
worth roughly one extra Sahuagin.

# Findings and residual risks

- **Rule 1 changes nothing on its own here.** With rule 2 alone the 1500 fights above ended exactly the same:
  `qualquer` takes the first in initiative, so whoever was wounded is already who rule 2 aims at. Rule 1
  matters only when someone else does the wounding (a Goblin in the same party, a character who starts the
  experiment below its maximum) or the focused one is healed to full.
- **[Issue #40](https://github.com/lsolagc/dnd5ecombatsimulator/issues/40)** makes `qualquer` draw its target:
  rule 1 then becomes what keeps the group on the wounded, and these numbers must be measured again.
- The characters act at random in this measure; with gambits of their own they would do better.
- A rerun of an experiment made before S3 takes the new rules, so it is a harder fight than the original.
