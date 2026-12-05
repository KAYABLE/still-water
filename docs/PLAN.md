# still water — RPG roadmap

What the project has, what a Dark Souls-esque RPG still needs, and the order to
build it in. Written after auditing the current systems, not as a generic checklist.

## Current state

**Combat**
- 8-way movement, sprint, roll and backstep with i-frames, stamina drain/regen.
- Light, heavy, running, rolling, jumping and shield attacks; combos and buffering.
- Block, parry, guard break, two-handing, lock-on with strafe locomotion.
- Weapon hitboxes, hurtboxes, hit reactions on enemies, permanent enemy death and
  resurrection at rest.

**Enemies and NPCs**
- Enemy detection, chase/attack/return states, profiles, rank-based pearls, loot drops.
- Friendly NPCs that stand and face the player, dialogue box, merchant buy/sell,
  blacksmith reinforce/upgrade, quest start/complete, hostile NPC component.
- Well checkpoints heal the player, refill stamina and resurrect the dead.

**Items and UI**
- Inventory, equipment banks (2 right hand, 2 left hand, 3 spells, 10 items).
- Pearls currency with a bottom-right counter and death-flight animation.
- HUD (health/stamina/equipment/pearls), inventory/equipment menu, rest menu,
  merchant menu, dialogue box, lock-on reticle, death screen.
- Enemy/dialogue/quest authoring tools in the Still Water Workshop dock.

**Persistence and death loop (implemented in this pass)**
- `SaveManager` autoload writes one JSON save to `user://still_water_save.json`.
- Autosave every 3 seconds while the player is alive, grounded and not control-locked,
  saving the player's actual standing position, plus event saves on inventory,
  equipment, quest/pearl changes, well rest and quit.
- Wells are respawn checkpoints. Interacting with a well stores its stand spot.
  Dying reloads the map and respawns the player at the last well; with no well used,
  the player returns to the map spawn point.
- Saved: player position/yaw, health/stamina, pearl balance, inventory stacks,
  equipment banks and active slots, weapon reinforce/upgrade levels, quest log,
  and the last well checkpoint.
- Not saved yet: dead enemies, opened shortcuts, world pickups, enemy corpses,
  camera yaw/pitch, and dropped currency.

## The missing pillars, in priority order

### 1. Persistence (first slice done)
- **Done:** autosave/load, well checkpoints, death respawn, quit-save.
- **Still needed:** save slots / New Game / Continue, persist dead enemies and
  opened shortcuts, recover dropped currency on death, save world item pickups,
  versioned migrations for future fields.

### 2. A complete death and checkpoint loop
- Death should cost something: drop carried pearls at the death spot and let the
  player recover them once. Dying again before recovery loses them.
- Wells should be a network: rest refills healing charges, respawns enemies, and
  becomes the default respawn point.
- Enemy deaths, opened doors, and broken shortcuts must survive a save/load.

### 3. Character progression
- Attributes (vigor, endurance, strength, dexterity, intelligence, faith — or a
  custom set) and level-up at a well. The rest menu already has a disabled
  **Level Up** row to hook into.
- Weapon scaling and requirements from attributes; spell requirements.
- Equip load and roll-speed breakpoints.
- Decide whether pearls are currency, XP, or both.

### 4. Magic, consumables and healing
- `SpellData` already carries `fp_cost` and `spell_scene`, but no casting exists.
- `ConsumableData` already carries `effect_id`/`effect_value`, but no item is used.
- Add an FP resource and HUD bar, cast and item-use inputs, spell execution,
  flask charges (refilled at wells), and healing/buff effects.

### 5. Combat feel and depth
- Hit-stop, camera shake, hit sparks/blood, weapon trails, damage numbers.
- Poise/stagger thresholds and guard-break criticals.
- Backstab and riposte, kick input (the attack kind exists, the binding does not).
- Status effects: bleed, poison, frost, buffs.
- Enemy feints, shields, dodges, ranged/caster archetypes, boss phases and boss bar.

### 6. Audio
There are currently no audio nodes or streams. Add footsteps, weapon impacts,
block/parry sounds, UI clicks, ambient loops, music, boss themes and a death sting.

### 7. Enemy and encounter variety
- Bake a navigation mesh; the current map has no `NavigationRegion3D`, so chase
  falls back to direct steering.
- Several enemy archetypes with distinct movesets and poise.
- Encounter groups, patrols, leashing and ranged pressure.
- One handcrafted boss encounter with phases and a boss health bar.

### 8. World structure
- Interconnected level with wells as checkpoints, fog gates, shortcuts that open
  from one side, locked doors and key items.
- Level transitions and a map or strong landmark navigation.
- Environmental storytelling and deliberate encounter placement.

### 9. Equipment depth
- Armor slots, rings/talismans, defenses and resistances.
- Equip load and roll-speed tiers.
- Upgrade materials instead of paying pearls directly at the smith.
- Infusions and optional durability.

### 10. Quest and dialogue depth
- Branching dialogue choices, stat/quest conditions, flags.
- Quest journal UI (the `QuestLog` data already exists).
- NPC schedules, consequences for NPC deaths, quest rewards and turn-ins.
- Dialogue conditions that can gate merchants, quests and endings.

### 11. UX and meta systems
- Pause menu, settings (audio/video/controls), control remapping, save slots.
- Boss health bar, FP/estus HUD, target switching, tutorials.
- Gamepad support pass over the input map.

## Suggested build order

1. Finish persistence: save slots, shortcut/enemy state, currency recovery.
2. Death loop: pearls dropped on death, well respawn/rest cycle, heal charges.
3. Progression: attributes, level-up at wells, weapon scaling, equip load.
4. Magic and consumables: FP, cast input, item use, flask charges.
5. Combat feedback and audio: hit-stop, shake, sparks, impact/UI/ambient sound.
6. One boss, one new enemy archetype, navmesh, encounter tuning.
7. Combat depth: poise, status effects, backstab/riposte.
8. World and content: more map, fog gates, shortcuts, quest journal, branching dialogue.
9. Polish: VFX, settings, tutorial, export builds.

## Save/load contract (current implementation)

- File: `user://still_water_save.json`, version 1.
- Autoload: `SaveManager` (`Scripts/Save/save_manager.gd`), registered after
  `QuestLog` in `project.godot`.
- Registration: `player.gd` calls `register_player()` at the end of `_ready`.
- Autosave: every 3 seconds when alive, grounded and not control-locked.
- Event saves: inventory/pearls changes, equipment changes, quest changes, well
  interaction, and application quit.
- Checkpoint: `WellZone._execute()` calls `set_checkpoint()`, which stores the
  grounded stand-spot position in front of the well.
- Death: `DeathScreen` calls `SaveManager.respawn()`. It saves the current run,
  reloads the current scene, and the new player is placed at the checkpoint, or
  at the map spawn if no well was used.
- Continue on launch: the player's saved standing position is restored. Dying is
  the only path that sends the player back to a well.

### Known limits

- One save file, no slots and no New Game flow.
- Scene switching is not supported; a save only loads into the scene it was made in.
- Enemy corpses, opened shortcuts, world pickups, camera yaw and dropped currency
  are not persisted yet.
- Weapon reinforce/upgrade levels are stored per resource path; save the file
  before quitting so runtime-mutated `.tres` values are reapplied.
