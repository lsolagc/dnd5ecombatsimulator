---
type: Service
title: Simulation batches — experiments running Combat::Simulator N times in the background
description: The SimulationBatch/SimulationRun models, SimulationRunJob (one per simulation, run in parallel by Solid Queue workers) and the simulation_batches screen that configure, run, poll, cancel and summarize up to 1000 seeded Combat::Simulator combats, with a single-JSON log download.
resource: app/jobs/simulation_run_job.rb
tags: [combat, ui]
generated:
  by: claude-code/claude-opus-5-5
  at: 2026-12-12T00:00:00Z
verified: { by: human:lsolagc, at: 2026-10-11T21:00:19Z }
sources:
  - id: batch-model
    title: app/models/simulation_batch.rb
    resource: ../../app/models/simulation_batch.rb
  - id: log-export
    title: app/models/simulation_batch/log_export.rb
    resource: ../../app/models/simulation_batch/log_export.rb
  - id: run-model
    title: app/models/simulation_run.rb
    resource: ../../app/models/simulation_run.rb
  - id: batch-job
    title: app/jobs/simulation_run_job.rb
    resource: ../../app/jobs/simulation_run_job.rb
  - id: batch-controller
    title: app/controllers/simulation_batches_controller.rb
    resource: ../../app/controllers/simulation_batches_controller.rb
  - id: batch-system-test
    title: test/system/simulation_batches_test.rb
    resource: ../../test/system/simulation_batches_test.rb
status: stable
---

# Overview

A batch runs [Combat::Simulator](/architecture/combat-simulator.md) several times
between two sides of `PlayerCharacter`s and [Monsters](/models/monster.md) (since
the Monster epic's G3) and aggregates the results.[^batch-model]

- **`SimulationBatch`**: `party_one_ids` / `party_two_ids` (Postgres bigint
  arrays of **Combatant ids**, `character.combatant.id`, never the sheet's:
  a `PlayerCharacter` and a Monster can share an id; since phase 5.1,
  2026-10-31; "Lado A" / "Lado B" in the UI), `requested_count` (1..1000),
  optional `seed`, `status` (`pending → running → completed | cancelled |
  failed`) and `error_message`. Validation: both sides non-empty, no
  combatant on both sides (a monster's copies fight on one side too),
  every id is the Combatant of an existing sheet (otherwise: "Combatente
  inexistente selecionado"). A
  `seed` forces `requested_count = 1`. Batches from before the switch (keyed
  by sheet id) were deleted by a migration (runs cascade).
- **Sheets are blueprints.** `combatant_settings` (jsonb, keyed by
  combatant id) holds each combatant's experiment parameters: starting
  `current_hit_points` (1..the maximum: a character's sheet's, never edited; a monster's
  `max_hit_points`), `armor_class` and `defenses` (`{ damage_type => "R" | "I" | "V" }`, one
  flag per type, a `Combatant::Defenses#to_h`; applied through
  `Combatant#defenses=`). A monster's entry has only `current_hit_points`,
  `armor_class`, `defenses`, `quantity` (see Copies), `max_hit_points` and `roll_hit_points`
  (#58; see Monster HP). Neither adjusts [weapons](/models/weapon.md): the card shows the sheet's,
  read-only (#84; the character's attack bonus, dice and type used to be settings). A character's entry also has its starting resources (#60), `resources`
  (`{ "uses" => { feature id => n }, "spell_slots" => { level => n } }`, 0..the maximum, the
  maximum by default; a feature or level the sheet does not have is dropped), checked against
  `resource_limits` (`{ "uses" => { feature id => { "name", "max" } }, "spell_slots" => { level => max } }`),
  frozen from the sheet when the batch is created (`SimulationBatch.resource_limits`; never from the
  form, and a maximum of 0 is left out) so the log keeps the name and maximum it ran with.
  `SimulationBatch#resources` passes them to the simulator's `resources:`. A batch saved before
  has neither key: its characters start full and nothing is validated. `before_validation` keeps exactly one entry per
  selected combatant (an unselected one's is dropped), when the batch is created keeps only the keys of its
  kind (a `quantity` or `roll_hit_points` sent for a character is dropped), and fills the missing
  ones from the sheet (`SimulationBatch.blueprint_settings`), so every batch
  records exactly what it ran with. `party_one`/`party_two` load fresh sheets, apply the
  settings **in memory only** (`combatant.assign_attributes`) and mark
  sheet and combatant `readonly!`, so an accidental save raises
  `ActiveRecord::ReadOnlyRecord`; the starting HP goes to the simulator instead
  (`SimulationBatch#hit_points`, `{ combatant id => current_hit_points }`, passed by
  `SimulationRunJob` as `hit_points:`), whose `Combat::Participant`s hold the
  HP, slots and uses, so the sheet never changes. AC and attack bonus are the sheet's final values (the Defense
  and Archery fighting styles already in them, since 2026-10-18); a batch saved
  before holds the base AC and attack bonus of its time, without them, so it
  runs, and "Repetir" repeats it, with a Defense fighter 1 AC and an Archery
  fighter 2 to hit lower than when it was saved, and shows that lower AC. Not
  migrated: those batches are test data (decided with the user).
  The snapshot also freezes each combatant's `name` into its entry, once (a
  missing name only, never rewritten, not even by `cancel!`'s `update!`), so
  the log's header keeps the name the batch ran with.
  `combatants=` reads the form (`{ combatant id => { side, current_hit_points, … } }`;
  the form's option values, card field names and `data-combatant-id` carry the combatant id)
  into the side arrays and settings (a number field that is not an integer keeps
  the text typed, for validation to refuse and the form to show back); `rerun` copies combatants, settings
  (without the frozen names and resource limits: the new batch freezes the current ones), count
  and seed into a new unsaved batch ("Repetir com ajustes").
- **Copies of a monster.** `combatant_settings[id]["quantity"]` (1..20,
  `MAX_QUANTITY`, 1 by default and when missing; only a monster has it) is how
  many identical copies of the monster fight: `party_one`/`party_two` list its
  one sheet that many times (the experiment page tallies them back into "Goblin
  ×4"), and the simulator numbers them, "Goblin 1" (`"7-1"`), "Goblin 2"… (see
  [Participant](/architecture/combat-simulator.md#participant)). Every copy has
  the entry's HP, AC and defenses, or each rolls its own maximum HP (see Monster HP). No variants
  of one monster: a leader is another sheet
  ([issue #54](https://github.com/lsolagc/dnd5ecombatsimulator/issues/54), closed).
- **Monster HP** (#58). `max_hit_points` is the copies' maximum, the stat block's (the average of
  its [hit dice](/models/monster.md)) by default, within `Monster#hit_points_range` ("Goblin: HP
  máximo deve estar entre 2 e 12"); the starting HP goes up to it. `roll_hit_points` (`true` only for
  the form's `"true"`, `false` by default) makes every copy roll its maximum in every simulation and
  start full: neither HP field is read (the form sends neither, disabled) and the entry keeps the
  stat block's. `SimulationBatch#max_hit_points` and `#roll_hit_points` pass them to the simulator's
  `max_hit_points:` and `roll_hit_points:` ([Contract](/architecture/combat-simulator.md#contract)).
  A batch saved before has neither key: the stat block's maximum, unrolled, and a rerun fills them.
  Each simulation's log lists the rolled maximums (`rolled_hit_points`, `actor_id` and
  `max_hit_points`, after `initiative`).
- **`gambit_settings`** (jsonb, keyed by combatant id): a copy of each
  combatant's [gambits](/models/gambit.md) taken when the batch is created, a monster's for all its copies
  (missing keys only, never rewritten); every run is simulated from it and the
  log's header lists it per combatant, so editing a character later never
  changes an old log. `rerun` takes the current rules. Each rule is copied with
  its readable texts (target, criterion, action, full rule), so renaming a
  feature later doesn't change the log either.
- **`SimulationRun`**: one row per finished combat — its `seed`,
  `elapsed_ms`, `winning_party`, `outcome`, the full result (`round_log`
  included) as `jsonb`, and three metrics extracted at save time by
  `SimulationRun.metrics(round_log)`.[^run-model]

# Execution

`SimulationBatchesController#create` saves the batch and enqueues
`requested_count` `SimulationRunJob`s at once (`ActiveJob.perform_all_later`).[^batch-controller]
Jobs run on **Solid Queue** in separate worker processes (`bin/jobs`, started
by `bin/dev`; in production inside Puma via `SOLID_QUEUE_IN_PUMA`).
Simulations are CPU-bound Ruby, so `config/queue.yml` runs one thread per
process and `JOB_CONCURRENCY` processes (default: half the CPU cores): one
batch's simulations run in parallel. Measured in development with 8
workers: 300 simulations in ~12 s, 1000 in ~39 s (was ~1 s per simulation,
in-process).

Each job runs one simulation:[^batch-job] it skips a finished batch, flips
`pending → running` and stamps `started_at` (conditional `update_all`),
loads **fresh** characters (the simulator mutates HP and spell slots in
memory), uses the batch seed or a `SecureRandom` seed, stores the run, and
`complete_if_done!` flips `running → completed` in one UPDATE guarded by
"runs ≥ requested_count", so of two workers finishing together exactly one
completes the batch. A raising simulation fails the batch (`fail!`) and the
remaining jobs skip.

**Cancelling** sets `status = cancelled`. Each job passes
`abort_if: -> { batch.cancelled_in_database? }` to the simulator, which checks
it before every round and raises `Combat::Simulator::Aborted`; the job
re-checks once more after the simulator returns, so a combat cancelled during
its last round is dropped too. Never saved, finished ones stay; jobs not yet
started skip. `cancelled_in_database?` must bypass the query cache
(`SimulationBatch.uncached`): jobs run under it, and the web process's UPDATE
does not clear a worker's cache, so a cached `false` would never see the
cancel (it did, until a test reproduced it with a raw UPDATE).

**Pace.** The status panel's "Ritmo" is `SimulationBatch#simulations_per_second`:
runs finished per second of wall-clock time since `started_at`; "Restante"
divides the runs left by it.

**Progress push.** After each run the job calls `broadcast_progress`: a
Turbo Stream `update` of the `batch_status` frame with `method="morph"`, over
`turbo_stream_from` the batch, rendering the same `_status` partial. Morphing
keeps the progress bar element, so its width eases (CSS transition) instead
of jumping. Pushes are throttled across workers to one per 0.2 s
(`progress_broadcast_at`, claimed with a conditional UPDATE); the final
completion, a cancel and a failure always push. Action Cable runs on **Solid
Cable** (its own database) in development and production, since the async
adapter only delivers within one process. The partial is rendered outside any
request, so its "Interromper" `button_to` carries no token field and Turbo
sends the page's CSRF token as a header. A slow `poll` (10 s,
`refresh="morph"` frame) only covers a dropped connection.

# Metrics

- **Win rate**: `group(:winning_party).count` over the runs (`nil` = draw or
  max rounds).
- **Healing done**: HP actually restored (`hp_after - hp_before` of every
  `heal` result, passives included). **Wasted healing**: the rest of each
  heal's `amount`, i.e. what rolled past the target's max HP.
- **Biggest damage in a round**: per round, the sum of HP removed by weapon
  attacks (their `hp_before`/`hp_after`), the riders each attack applied
  (its `riders`; Eldritch Strike's, without an effect, adds nothing) and `damage`
  effects — after resistances, without overkill below 0 HP; the batch keeps
  the max.

# UI

`simulation_batches#new` is the experiment builder: one panel per side
(blue A, orange B, the dataviz-validated categorical pair), each with a
picker (characters and monsters in their own `optgroup`s, a monster as "Goblin —
CR 1/4") that clones a server-rendered `<template>` combatant card (one per
sheet; a combatant picked on one side is disabled in both pickers). A monster's card
has the quantity, the maximum HP (#58: its hit dice and range under it in mono, "2d6 · 2–12", and a
"Rolar" toggle button glued to it), the starting HP, the AC, the defenses and its weapons read-only.
The starting HP follows the maximum while it is full (`followMax`); "Rolar" (`toggleRoll`, a hidden
`roll_hit_points` input with a blueprint, so it counts in "N ajustes" and "Restaurar ficha" turns it
off) disables and fades both HP fields and shows "Rolar •" in the edited color;
the side counters and the run bar's summary add up the copies as the quantity is
typed (blank or invalid: one). The quantity is no edit of the sheet: it is not in
"N ajustes" and "Restaurar ficha" leaves it. Each
card edits the settings above; fields that differ from the sheet get an
`is-edited` marker and a per-card "N ajustes" count with "Restaurar ficha",
a "×" removes the card, and defenses are R/I/V chips inside a `<details>`
(summary "R fogo · I veneno"). A character's card has "Recursos no início": one row per
resource (uses by name, then spell slots by level, `SimulationBatch.resource_list`), the name
right-aligned against a narrow `− [n] +` stepper and its "/max" (the `step` action keeps it in
0..max); an adjusted one counts in "N ajustes" and "Restaurar ficha" refills it. A read-only gambits line
lists the combatant's *enabled* rules as they are now (the copy above is taken
on create, also for `?from=` reruns), or "Ação aleatória" when none is on, with
for a character only, an "Editar gambits" link to the gambits screen; with 4+ cards on a
side, each line collapses to one ellipsized row (full text in `title`). Both
screens follow the [design system](/ui/design-system.md) (SidePanel, CombatantCard, GambitSummary,
RunBar, Roster, RunProgress, WinBar, MetricTile). A run bar (sticky on
desktop, static on phones) holds count and seed — the Stimulus
`simulation-form` controller disables the count at 1 while a seed is typed,
and its help text then reads "Travado em 1 com seed." —
and a live "A contra B · N simulações" summary. Validation errors re-render
the cards with the submitted values.

`#show` lists each side's combatants (a monster once, "Goblin ×4") with the parameters they ran with and
their gambits from the batch's own copy (`gambit_settings`): "Gambits · N de M
ligadas" opening the rules in order (switched-off ones dimmed and marked
"(desligado)"), collapsed by default on sides with 4+ entries, or
"Gambits · Aleatório" when none is on. A monster's stats line shows its informed maximum
("HP 6/10 · CA 15"), or, rolled, "HP 2d6 por cópia (2–12) · CA 15". A character's adjusted resources are tags in the
edited color ("Superiority Dice 0/4"), and a "Ver recursos ▾" button opens a native
`popover` with all of them (Recurso / Início / Máx.), placed under the button by the
`anchored-popover` Stimulus controller (the browser's default is the viewport's center,
which reads as a modal). The
status lives in a `batch_status` turbo-frame, updated by the pushes above
(finished count, progress bar, average `elapsed_ms`, pace in simulations per
second since `started_at`, time left at that pace, "Interromper"). Once finished the frame
renders a headline ("Lado B venceu 52,0% dos combates"), a 100% win-rate bar
(A / sem vencedor / B, with a legend carrying the numbers), tiles for
healing done, wasted healing (also as a share of healing rolled), biggest
round damage and average time, and "Baixar logs (JSON)" (`#logs`):
`SimulationBatch#logs_json`, which delegates to `SimulationBatch::LogExport.new(batch).json`
(phase 4.3), one pretty `simulacoes-batch-<id>.json`
(`application/json`). It opens with a `header`: `batch` (`id`, `status`,
`requested_count`, `seed`, `summary`) and `parties` (`party_one`/`party_two`,
per combatant `id` (its combatant id, like the log's `actor_id`/`target_id`, but for
a monster's copies, whose ids there are `"7-1"`, `"7-2"`…), the frozen `name`, `settings` (its `combatant_settings`
entry without the name) and `gambits` (`mode`, `rules`, from `gambit_settings`
through `Gambit.log_section`)). Then `simulations`, one per run in id order:
`simulation` (1..n), `seed`, `elapsed_ms`, `outcome`, `winning_party`,
`total_rounds`, `draw`, `initiative`, `round_log`. jsonb does not keep key
order, so the export rebuilds the hashes in that order, and below it in the
order the simulator builds them (`SimulationBatch::LogExport::SIMULATION_LOG_ORDER`): each
initiative entry, round and turn (`Combat::TurnRecord`), its action, results
(attack and effect entries), riders (`Combat::Rider`), `roll_outcome` and
`attack_roll`. One order serves every kind of entry it covers (a weapon attack
and an effect share the results' order, every action type the action's), each
kind keeping its own keys' relative order; a key it does not know (an older run's) goes after the known ones
of its hash, and `modifiers` keep the stored order. A turn's `engaged_with` is keyed by ids, which jsonb sorts too:
the export puts them back in the simulation's initiative order. The column stays jsonb.[^log-export]
Runs saved before
2026-10-17 carry their old keys (a `gambits` section, `message`s, no
`initiative`) after the known ones, and their batches no frozen names (`name:
null`); they are kept as they are, not migrated.

# Verification

`test/system/simulation_batches_test.rb` drives the whole flow in a browser:
several characters per side with edited parameters (and the sheet left
unchanged), repeating an experiment and restoring the sheet values, the
one-side-only picker, the 1000 and max-HP caps (blocked by the browser), the seed
locking the count, a seeded batch summarized and its JSON log downloaded from the
running server, the progress frame picking up a run created after the page
loaded, cancellation, and Campeão against 4 goblins run to the end and
repeated.[^batch-system-test] System tests do not run the job
while the page is open (`perform_enqueued_jobs` runs it synchronously), so
aborting the *in-flight* combat is only covered by the job and
`Combat::Simulator` tests. Seed 42 is the deterministic screenshot
scenario: the same seed reproduces the same summary.

[^batch-model]: Source: `app/models/simulation_batch.rb`

[^log-export]: Source: `app/models/simulation_batch/log_export.rb`

[^run-model]: Source: `app/models/simulation_run.rb`

[^batch-controller]: Source: `app/controllers/simulation_batches_controller.rb`

[^batch-job]: Source: `app/jobs/simulation_run_job.rb`

[^batch-system-test]: Source: `test/system/simulation_batches_test.rb`
