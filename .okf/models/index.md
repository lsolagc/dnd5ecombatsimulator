# Models

* [PlayerCharacter](player-character.md) - Character record: ability scores, class, level/proficiency, HP.
* [PlayerClass](player-class.md) - D&D 5e class definition: hit die, spellcasting modifier.
* [ClassLevelProgression](class-level-progression.md) - Per-level table of proficiency bonus, ASI flag, attacks-per-action.
* [Combatant](combatant.md) - Polymorphic in-combat participant, tracking in-combat HP.
* [Weapon](weapon.md) - One weapon of a Combatant's list (character or monster): melee or ranged, range, to-hit, damage; one Attack option each.
* [Monster](monster.md) - SRD stat-block creature (CR, size, creature type), second kind of Combatant; actions and traits as MonsterFeatures.
* [ClassFeature](class-feature.md) - Identity/base behavior of a class ability, separate from spells.
* [ClassFeatureUnlock](class-feature-unlock.md) - Per-level unlock/scaling row; bridge to the combat effect pipeline via effect_payload.
* [Feature resources](feature-resources.md) - Read before adding or changing a class's features: how a feature says what it spends (uses of its own or a pool) and what the engine cannot run yet.
* [Spellcasting subsystem: Spell, SpellSlotProgression, PlayerCharacterSpell](spell.md) - Minimal spellcasting subsystem (catalog, per-ClassFeature slot table, prepared spells) built for the Eldritch Knight.
* [Gambit](gambit.md) - FFXII-style turn rule (target + criterion + action), up to 6 per owner, evaluated by Combat::Simulator.
