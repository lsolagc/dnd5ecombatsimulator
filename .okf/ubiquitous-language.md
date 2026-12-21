---
type: Glossary
title: Ubiquitous language
description: The project's agreed vocabulary in one place (action, Attack action, attack, effect, rider, action cost, feature book, combatant, monster, participant, encounter, engaged, simulator, gambit policy, turn executor; voluntary and automatic features; effect kinds; resource, use; condition, status, criterion), with each term's name in code and its meaning, so code, UI and docs use the same words.
tags: [combat, gambits]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-20T00:00:00Z
verified: { by: human:lsolagc, at: 2026-10-11T21:31:58Z }
sources:
  - id: issue-43
    title: "GitHub issue #43: rename the gambit condition to criterion in code and UI"
    resource: https://github.com/lsolagc/dnd5ecombatsimulator/issues/43
---

# How to use this page

Every term the project agreed on with the user lives here, and only here.
Other concepts link to this page instead of redefining a term. When a term
changes, change it here and log it.

# Actions

Agreed on 2026-10-11, when the basic attack moved into
[the Combat::* pipeline](/architecture/combat-effect-pipeline.md). The
decisions behind it are in
[Combat action language](/architecture/combat-action-language.md).

| Term | In code | Meaning |
|---|---|---|
| **Action** | `Combat::CombatAction` | What a combatant does with the action of its turn: Attack, cast a spell, use a feature; later Disengage, Dodge, Hide. |
| **Attack action** | `CombatAction(source_type: :attack)` | The action every combatant has, with one of its **weapons**; a **monster** with a **multiattack** attacks only through it. It holds `attacks_per_action` attacks (Extra Attack). War Magic's bonus is not one: it is a single weapon attack. |
| **Weapon** (arma) | `Weapon`, a list on the `Combatant` | What a combatant attacks with: melee or ranged, range (feet; squares on screen), to-hit, damage dice and type. A character's dice get its STR or DEX; a monster's numbers are its stat block's, final. One Attack option each. Not a feature: a **multiattack** lists weapons by slug. |
| **Attack** | one weapon attack inside the Attack action | One attack roll against one target; on a hit it produces a damage effect. |
| **Effect** | `Combat::EffectInstance` | The atomic outcome of an action: damage or healing, with an optional attack roll or saving throw. |
| **Action option** | `Combat::ActionOption`, listed by `Combat::Participant#action_options` | One action an actor can take this turn (Attack, one per weapon, for a monster with a multiattack one per multiattack instead; a feature or maneuver, a spell; Action Surge is added by the **gambit policy**), before it runs. A gambit's pick is the same option with the rule's target and gambit. Not an Action: running it (`TurnExecutor#run`) builds the `CombatAction`. The participant lists them since phase 3.5. |
| **Rider** | `Combat::Rider` (`app/services/combat/rider.rb`); in the log, the `riders` list of the attack action (the riders chosen for it: `feature_slug`, `feature_name`) and of each attack (the riders it applied, empty on a miss: the feature, its effect when it has one, `statuses` when it applied any); the `rider` effect kind (Eldritch Strike) | An effect that rides along on an **attack**: chosen with the action or triggered by it, applied when the attack hits, on top of the attack's own damage. Today the Battle Master maneuvers (their die and, for Distracting Strike, the `next_attack_advantage` **status**) and Eldritch Strike (`kind: rider`, `event: weapon_hit`: the hit leaves disadvantage on the target's next save against the attacker's spells); later Divine Smite, Sneak Attack, Hunter's Mark. An attack can carry several. Agreed on 2026-10-18 as attack-only: whether something can ride on a spell or a feature is decided when the first such case arrives. |
| **Action cost** | the `as` of a `grants_activity` (`action` \| `bonus_action` \| `reaction`, PHB terms) | What doing something takes from the turn's economy. Distinct from **Action** (the activity itself). Declared, not charged yet (issue #39). |
| **Feature book** | `Combat::FeatureBook` | What a combatant knows how to do in a simulation: its unlocked features, which of them are actions, the ones the simulator runs by rules of its own (read by effect kind: Action Surge, War Magic, Eldritch Strike, Indomitable), whose uses each spends and the uses it starts with. Read-only: the uses left are combat state, kept by the **participant**. |
| **Combatant** | `Combatant` (the record), and "a combatant" in prose | The sheet's combat stats (ability scores, AC, max HP, **weapons**, defenses), persisted; the parent of anything that fights (`PlayerCharacter` and **Monster**). Never written by a simulation. Its id identifies who fights in a batch and in the log (`actor_id`, `target_id`), never the sheet's (phase 5.1, 2026-10-31). |
| **Defenses** (defesas) | `Combatant::Defenses` (`Combatant#defenses`); a batch's `settings["defenses"]`; the R/I/V chips | What a combatant does to damage of each type: immunity (`I`, takes none), resistance (`R`, half, rounded down) or vulnerability (`V`, double). One per damage type at most (validated); a type with none takes the damage as rolled. Damage types only: conditions are a separate section. Agreed on 2026-10-26 (phase 4.2). |
| **Monster** (monstro) | `Monster` (`app/models/monster.rb`), its actions and traits `MonsterFeature` | A creature from an SRD 5.1 stat block (challenge rating, size, creature type), the second kind of **Combatant**. Its attacks and traits are features in the effect vocabulary, with the stat block's final values; it has no class or level (it fights as level 1). In combat since the Monster epic's G2 and in experiments since G3 (2026-12-06), in up to 20 copies; with gambits of its own since S3. |
| **Participant** | `Combat::Participant` | Who fights in one simulation, built from a sheet when it starts (one per **copy** of a monster's sheet, numbered: "Goblin 2", id `"7-2"`): owns current HP, spell slots left, uses left, the **statuses** it carries and its feature book, and reads everything else from the sheet (its `delegate` list is the contract a sheet, `PlayerCharacter` or **Monster**, meets). |
| **Encounter** | `Combat::Encounter` (`app/services/combat/encounter.rb`) | The fight as a whole, one per simulation: the two parties of participants and the initiative order. Answers who is on whose side (`party_for`, `allies_of`, the participant included, `enemies_of`), who is standing (`alive`, `first_living_enemy` in initiative order) and whether it is `over?`; at the start and end of each turn (`start_turn`, `end_turn`, dead actor included) it expires the statuses the actor applied that end then. Agreed on 2026-10-18 (phase 3.4). |
| **Engaged** (engajado) | `Combat::Engagement#engaged?(actor, target)`, `Encounter#engagement`; in the log, each turn entry's `engaged_with` | A is engaged with B when A can act (not at 0 HP; other conditions come with issue #45) and A's longest melee weapon reaches the distance between them. It has a direction: a tail at 20 ft engages the paladin, whose sword does not reach back. There is no map: a pair has a distance only once a melee attack brought them close (the weapon's reach, or a melee spell's range); every other pair is far. A melee attack on someone out of reach moves the attacker there and leaves everyone else behind; shooting never moves anyone; a pair's distance only shrinks. Moving away costs nothing yet (no opportunity attack until issue #39). Agreed on 2026-12-20 (issue #79). |
| **Simulator** | `Combat::Simulator` (`app/services/combat/simulator.rb`) | The combat orchestrator: one seeded fight from two parties of sheets. Builds the **encounter**, rolls initiative, runs the rounds and each turn's start and turn passives, and returns the result. Was `CombatSimulatorService` until phase 3.5 (2026-10-19). |
| **Gambit policy** | `Combat::GambitPolicy` (`app/services/combat/gambit_policy.rb`) | How a gambit-driven actor chooses, one per simulation: its enabled rules by priority (its own, or a batch's copy), the first one whose action is offered and whose **criterion** finds a target, and the log of the rule. Agreed on 2026-10-19 (phase 3.5). |
| **Turn executor** | `Combat::TurnExecutor` (`app/services/combat/turn_executor.rb`) | One actor's turn in an encounter: by the **gambit policy** or at random, chains Action Surge and War Magic, runs the actions through the pipeline and returns the **turn records**. Agreed on 2026-10-19 (phase 3.5). |

# Voluntary and automatic features

Agreed on 2026-12-07 (issue #59). Who decides to use a feature and what it
spends are separate questions: a maneuver and Second Wind are both voluntary,
and spend different things.

| Term | In code | Meaning |
|---|---|---|
| **Voluntary feature** (feature voluntária) | `ClassFeatureUnlock.voluntary?` | A feature the player decides to use, whatever it spends: Second Wind, Action Surge, Indomitable, War Magic, a maneuver. |
| **Automatic feature** (feature automática) | neither voluntary nor a `resource_pool` | A feature that applies by itself, with nothing to decide: Improved Critical, Survivor, Eldritch Strike. |

A **resource pool** (Combat Superiority) is neither: the player decides on what
spends it. Avoid **executable** for a voluntary feature: an executable effect is
any `effect_payload`, the automatic ones included.

# Effect kinds

Agreed on 2026-10-18 (phase 5.2 of the DDD refactor). A feature's mechanics
are declared in its `effect_payload` by `kind`, from one finite vocabulary
(`ClassFeatureUnlock::EFFECT_KINDS`, see
[ClassFeatureUnlock](/models/class-feature-unlock.md)); the engine never reads a
feature's name. Besides `heal`, `damage` and `modifier`:

| Term | In code | Meaning |
|---|---|---|
| **Extra action** | `kind: extra_action` | One more action on the turn (Action Surge). |
| **Grants activity** | `kind: grants_activity` | `count` activities (`activity`: `weapon_attack`, `disengage`, `hide`, or a list to choose one from) at an **action cost** (`as`), optionally only once the turn's action did something (`after: { cast_with_action: cantrip \| any_spell }`): War Magic, Improved War Magic; Nimble Escape (`[disengage, hide]`, no `after`). |
| **Rider** (effect kind) | `kind: rider` | See **Rider** above: declared with `event`, `applies`, `against` and `ends`. |
| **Reroll** (Rerolagem) | `kind: reroll`, `Combat::Reroll` | Roll a `roll` (`saving_throw`) again `when` it `failed` (Indomitable), spending a use; with advantage or disadvantage only one die is rerolled (`Dice::D20Roll#reroll_lower_die`). One rule for every source, applied wherever a save is rolled. |
| **Resource pool** | `kind: resource_pool` | A shared pool of uses: every feature with the same `resource_name` spends it, each as often as it likes until the pool runs out, and has no uses of its own (Combat Superiority's superiority dice, paid by the maneuvers). |
| **Multiattack** (ataque múltiplo) | `kind: multiattack`, only in a `MonsterFeature` | The weapons a **monster** attacks with in its turn, one attack each, in a fixed order (`attacks: [bite, spear]`), each at its own target. A monster may have several; with any, it always uses one, picked by its gambits or at random. Not Extra Attack (`attacks_per_action`), a character's. |
| **Advantage** (effect kind) | `kind: advantage`, only in a `MonsterFeature` | Rolls a `roll` (`weapon_attack`) with advantage in the case `when` names: Blood Frenzy's, against a **wounded** target. |
| **Turn record** | `Combat::TurnRecord` | One entry of a round's turns in the `round_log`: who acted, the action, its effects and the gambit behind it. |

# Resources and uses

Agreed on 2026-12-07. How a class feature declares its resource:
[Feature resources](/models/feature-resources.md).

| Term | In code | Meaning |
|---|---|---|
| **Resource** (recurso) | the `resource_at_least` **criterion** | What a **combatant** turns to (a que recorre) to use a **voluntary feature** or cast a spell. It has a maximum, a number or unlimited: the Barbarian's level 20 Rage is an unlimited resource, not the lack of one. The Attack action, cantrips and **automatic features** spend none. The word is for all of them at once; a sentence names the resource itself: two uses of Action Surge, four superiority dice, three spell slots. |
| **Use** (uso) | `uses` / `uses_formula` / `unlimited_uses` of an unlock (`ClassFeature#uses_at`) | A feature's resource: one time it can be used within an interval. At the table the interval is usually a short or long rest; in the simulator it is one fight, the only one it counts today, though some features have a shorter one (Sneak Attack: one turn). |
| **Spell slot** (espaço de magia) | `Combat::Participant#available_spell_slots` | What casting a spell that is not a cantrip spends. Not a use: a monster's spells per day (Rakshasa, not built yet) will have uses instead of slots. |
| **Maximum, starting, left** (máximo, inicial, restante) | maximum: `ClassFeature#uses_at`, `PlayerCharacter#spell_slots`; left: `Combat::Participant#uses_left`, `#available_spell_slots` | The three amounts of a resource: the most the sheet allows, what the participant starts the fight with, what it still has. Starting equals the maximum today; an experiment will be able to set it lower, down to none, as it does with HP ([issue #60](https://github.com/lsolagc/dnd5ecombatsimulator/issues/60)). |

# Conditions, status and criteria

Agreed on 2026-10-11. "Condição" used to mean three things: a 5e condition,
the test in a [gambit](/models/gambit.md) rule and when a passive effect applies (its `when` since 2026-12-12).

| Term | In code | Meaning |
|---|---|---|
| **Condition** (condição) | `immunities["conditions"]` (also in `resistances`/`vulnerabilities`) | Only the 15 official 5e conditions: poisoned, stunned, paralyzed, and so on. Nothing applies a condition yet. |
| **Wounded** (ferido) | `Combat::Participant#wounded?` | Below the maximum HP, by any amount. Not the 2024 rules' Bloodied (half the HP or less). |
| **Status** | `Combat::Status` (`kind`, `source`, `ends`), carried by the participant it is on (`Participant#add_status`, `#take_statuses`, `#status?`, `#expire_statuses!`, `#shorten_statuses!`); kinds in `Combat::Status::KINDS`; a maneuver payload's `statuses` | Anything on a combatant that lasts for a duration: a condition, a buff or debuff that is not a condition (Bless), the Distracting Strike or Eldritch Strike mark. A condition is one kind of status. Today two kinds: `next_attack_advantage` (Distracting Strike, `ends: source_turn_start`) and `disadvantage_on_next_save` (Eldritch Strike, `ends: source_next_turn_end`: until the end of the source's next turn, used up by the source's next spell at the carrier that calls for a save). One per kind and source on a carrier: the same source applying it again renews it. Conditions, durations in rounds and a gambit criterion on a status are issue #45. |
| **Criterion** (critério) | `Gambit#criterion` (and `criterion_value`), the "Critério" field of the gambits screen; renamed from `condition` on 2026-12-12[^issue-43] | The test in a gambit rule: `any`, `hp_below`, `marked`, `resource_at_least`, and so on. |

Words avoided on purpose: **trigger** (gatilho) already names a passive
effect's `trigger` in the payload, and **check** (teste) collides with
saving throws and ability checks.

[^issue-43]: Source: GitHub issue #43: rename the gambit condition to criterion in code and UI
