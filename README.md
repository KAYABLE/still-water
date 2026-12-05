# still water

A Dark Souls–esque action RPG built in **Godot 4** (Forward+). Third-person
combat, wells as checkpoints, pearls as currency, and a death loop that sends
you back to the last well you touched.

**Status:** playable vertical slice. Combat, UI, NPCs and save/load work end to
end on the test map; the world, progression and audio are still missing.

---

## Progress since the last commit (`5133fb0 — few updates`)

This pass turned the prototype into something with a loop you can repeat.

### Persistence and the death loop (new)
- **`SaveManager` autoload** — one JSON save at `user://still_water_save.json`
  (version 1), autosaved every 3 seconds while alive/grounded, plus event saves
  on inventory, equipment, quest, pearl and rest changes, and on quit.
- **Wells are checkpoints** — resting stores the stand spot; dying reloads the
  scene and respawns you there (or at the map spawn if no well was used).
- Saved: position/yaw, health/stamina, pearls, inventory stacks, equipment
  banks and active slots, weapon reinforce/upgrade levels, quest log, checkpoint.
- **Death screen** — appears after the death clip plays, pauses the tree,
  offers a single Restart.
- Not saved yet: dead enemies, opened shortcuts, world pickups, corpses,
  camera yaw, dropped currency.

### NPCs, quests and economy (new)
- **`NPC` system** with `STORY` and `MERCHANT` kinds — NPCs stand up, face the
  player, open their UI, then sit back down on close (sitting clips reuse the
  DS1 animation library).
- **Dialogue box** — visual-novel style pages, advanced with *E*.
- **Merchant menu** — buy, sell (half value), talk, leave; blacksmiths add
  **Reinforce (+1 → +10)** and **Upgrade (rank 0 → 3)**, which write into the
  equipped `WeaponData` and follow the weapon into combat.
- **Quest log autoload** — `QuestLog.start/complete/is_active`, driven by
  `QuestData` resources, with start/complete/changed signals.
- **Pickups** — `PickupZone` + `ItemPickup` scene for world items.

### Enemies (new)
- **`EnemyProfile` resources** — name, health, damage, attack range, chase
  speed, rank (Common/Elite/Named/Boss), pearl payout, weapon scene and loot
  drops, copied onto the enemy at `_ready()`.
- Rank-based pearls and item drops left as world pickups on death.

### Items, equipment and UI
- Equipment controller rework (+383 lines): banks, active slots, equip flow
  wired through the menu and HUD.
- Inventory menu rework — filters/cells, equipment slots, pearl counter with
  the death-flight animation.
- Rest menu, interaction prompt, HUD and theme updated to the new gothic frame
  style; `ui_style.gd` / `ui_theme.tres` refreshed.

### Combat and player
- `CombatController`, `player.gd`, `player_animator.gd`, `player_camera.gd`,
  `lock_on.gd`, health/stamina all extended — more attack coverage, tighter
  lock-on and camera behaviour, animation-builder additions.

### Tooling and docs
- **Still Water Workshop** editor dock (`addons/stillwater_workshop/`) —
  author `EnemyProfile`, dialogue and quest `.tres` files and attach them to
  the selected node in one click.
- New docs: [`docs/PLAN.md`](docs/PLAN.md) (full roadmap + save contract),
  [`docs/CONTENT_TOOLS.md`](docs/CONTENT_TOOLS.md) (Workshop usage),
  [`docs/NPC_GUIDE.md`](docs/NPC_GUIDE.md).
- Removed two stale native DLLs from version control.

---

## What already works

- **Combat:** 8-way movement, sprint, roll/backstep with i-frames, stamina
  drain/regen; light/heavy/running/rolling/jumping/shield attacks with combos
  and buffering; block, parry, guard break, two-handing, lock-on with strafe
  locomotion; weapon hitboxes/hurtboxes, hit reactions, permanent enemy death
  and resurrection at rest.
- **UI:** HUD, inventory/equipment menu, rest menu, merchant menu, dialogue
  box, lock-on reticle, death screen, pearl counter.
- **Interaction:** wells, pickups, NPCs, interaction prompts.

## What's missing (priority order)

See [`docs/PLAN.md`](docs/PLAN.md) for the full audit. Highlights:

1. Persistence: save slots / New Game / Continue, dead-enemy and shortcut
   state, dropped-pearl recovery, versioned migrations.
2. Death loop economy: drop pearls on death, recover them once, well rest
   refilling healing charges and respawning enemies.
3. Character progression: attributes, level-up at wells (the rest menu has a
   disabled **Level Up** row waiting), weapon scaling, equip load tiers.
4. Magic and consumables: FP bar, casting, item use, flask charges.
5. Combat feel: hit-stop, camera shake, sparks, damage numbers, poise,
   backstab/riposte, status effects.
6. Audio: **none exists yet** — footsteps, impacts, UI, ambient, music.
7. Content: navmesh (chase is currently direct steering), more enemy
   archetypes, one boss, interconnected level with fog gates and shortcuts.

## Running it

```bash
godot --path .
```

Open `project.godot` in Godot 4.7+ and press *Play*. The main scene is the
test map.

## Repository notes

- Branch `main` tracks `origin/master`.
- Large animation GLBs are gitignored (GitHub 100 MB limit); the DS1
  animation library is referenced, not shipped.
