---
type: Report
title: Monster gambits — mechanics impact report
description: What the Sahuagin's gambits (epic Monster, S3) changed in combat, the proof on the golden files, the measured effect of a group on the three seed characters, and what its rule at the wounded is worth.
tags: [combat, gambits]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-08T00:00:00Z
status: draft
---

# Mechanical change

The Sahuagin follows two [gambits](/models/gambit.md) instead of acting at random: 1. `Inimigo: HP < 100%
→ Mordida + Lança`, 2. `Inimigo: qualquer → Mordida + Lança` (see [Monster](/models/monster.md)). It makes
the same attacks as before; only the **target** changes. At random each attack of each copy drew a living
enemy; with the rules every copy aimed at the first in initiative (the first wounded, rule 1), so a group
concentrated on one enemy until it fell. Since 2026-12-08 a rule draws among those who fit
([rng-streams-impact.md](/architecture/rng-streams-impact.md)): the group stays on the wounded, not on one of them.
The Goblin has no rules and is unchanged.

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

Measured again on 2026-12-08, with rules that draw their target: 103 (20.6%), 336 (67.2%) and 459 (91.8%) wins with 5, 6
and 7 Sahuagins, about 4 points less. Rule 1 keeps most of the focus.

# Findings and residual risks

- **Rule 1 changed nothing on its own** while `qualquer` took the first in initiative. With rule 2 alone the 1500 fights above ended exactly the same:
  whoever was wounded was already who rule 2 aimed at. Now that `qualquer` draws, rule 1 is what keeps the group on
  the wounded.
- The characters act at random in this measure; with gambits of their own they would do better.
- A rerun of an experiment made before S3 takes the new rules, so it is a harder fight than the original.
