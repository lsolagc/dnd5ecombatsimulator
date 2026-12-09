# Architecture

* [System Architecture Overview](overview.md) - High-level layering of the simulator and how requests flow through it.
* [Combat effect-execution pipeline (Combat::*)](combat-effect-pipeline.md) - The path every combat action takes (Attack, class features, spells): CombatAction, EffectResolver, EffectExecutor, ActionRunner.
* [Combat action language — action, attack, effect](combat-action-language.md) - The project's vocabulary for combat actions, why the basic Attack action runs through the pipeline, and the open action-economy milestone.
* [Phased migration off EncounterService onto Combat::*](combat-migration-strategy.md) - How the pipeline was introduced additively, and why the combat simulator became the official orchestrator and EncounterService was removed.
* [Combat::Simulator — seeded, feature-aware combat orchestrator](combat-simulator.md) - The official combat orchestrator: basic attacks, class features, spells and gambits, seeded for reproducibility.
* [Simulation batches](simulation-batches.md) - Background job running Combat::Simulator up to 1000 times, with progress polling, cancellation, summary metrics and a single-JSON log download.
* [Passive effect triggers (always / turn_start / turn_end)](passive-effect-triggers.md) - The trigger + conditions extension to effect_payload behind passives like Champion's improved critical.
* [Gambits — design decisions](gambits-decisions.md) - The design decisions behind the FFXII-style gambits, grouped by subject, each with its reason; reviewed by the user.
* [Gambits — mechanics impact](gambits-impact.md) - What the gambits changed in combat, how it was validated, and the measured effect on Brenna x Corwin.
* [Monster gambits — mechanics impact](monster-gambits-impact.md) - The Sahuagin's gambits make a group focus on the wounded: the measured effect against the three seed characters.
* [Independent dice and choices, and gambits that draw their target — mechanics impact](rng-streams-impact.md) - The bias between dice and choices removed and "qualquer" drawing its target: proof, and the measured effect (a rule with "qualquer" is much weaker against a group).
* [War Magic — mechanics impact](war-magic-impact.md) - War Magic's bonus cut from a whole Attack action to one weapon attack: the proof on the golden files and the measured effect on the Eldritch Knight.
* [Critical hits roll twice the dice — mechanics impact](critical-hit-dice-impact.md) - A critical hit rolls twice the dice instead of doubling one roll, one attack_roll shape for weapon and spell attacks, and the download's key order: proof on the golden files and measured effect.
* [Indomitable against spell saves — mechanics impact](indomitable-spell-saves-impact.md) - Indomitable rerolls a failed save against any effect, Fireball included, one die of an advantage/disadvantage pair: proof on the golden files and measured effect.
* [Eldritch Strike kept for a save — mechanics impact](eldritch-strike-save-impact.md) - Eldritch Strike's disadvantage is used up only by a spell that calls for a save, not by Fire Bolt: proof on the golden files and measured effect.
* [Eldritch Strike expires — mechanics impact](eldritch-strike-expiry-impact.md) - Eldritch Strike's disadvantage expires at the end of the knight's next turn (dead or alive): proof on the golden files and measured effect.
