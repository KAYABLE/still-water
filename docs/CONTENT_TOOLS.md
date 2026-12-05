# Content Tools

The **Still Water Workshop** is an editor dock for authoring the three content assets
the game consumes. It lives at `addons/stillwater_workshop/` and is enabled in
`project.godot`.

Open it from the **Workshop** tab on the right side of the editor (the bottom-left
dock slot: next to the Inspector / Node / History docks). You can drag the tab
anywhere you like. If the dock is not there, enable **Still Water Workshop** in
**Project → Project Settings → Plugins** and restart the editor.

Every tab saves a `.tres` under `res://Resources/Generated/<Folder>/` and can attach the
result to the node currently selected in the Scene tree with one click.

---

## Enemy tab → `EnemyProfile`

Fills `Scripts/Enemies/enemy_profile.gd`. Attach it to an `Enemy`'s `profile` property;
the enemy copies these values over its own exports in `_ready()`.

| Field | Effect |
|---|---|
| Name | display name (used for the file name) |
| Max health / Damage / Attack range / Chase speed | the enemy's combat stats |
| Rank | Common / Elite / Named / Boss — drives the default pearl payout |
| Pearls | `-1` = use the rank table, `0`+ = fixed payout |
| Weapon | optional `PackedScene` spawned into the right hand, replacing the default |
| Drops | items left as world pickups when the enemy dies |

Two instances of `Dummy.tscn` can now be a common soldier and a named knight by
pointing at different profiles.

---

## Dialogue tab → `DialogueData`

Fills `Scripts/NPC/dialogue_data.gd`. Attach it to an NPC's `dialogue` property. When
set, it wins over the NPC's inline `dialogue_lines`.

- **File name** — the asset name on disk (e.g. `wanderer_intro`).
- **Speaker** — blank uses the NPC's `display_name`.
- **Pages** — one page per line; empty lines are dropped.

---

## Quest tab → `QuestData`

Fills `Scripts/Quests/quest_data.gd`. Attach it to an NPC's `quest` property, then tick
`gives_quest_on_talk` and/or `completes_quest_on_talk` on the NPC.

- **ID** — stable key for saves and future quest conditions.
- **Title / Summary / Objectives** — display text (objectives one per line).
- **Reward pearls / Reward items** — paid by `QuestLog.complete(quest)`.

Runtime API: `QuestLog.start(quest)`, `QuestLog.complete(quest)`,
`QuestLog.is_active(quest)`, `QuestLog.is_completed(quest)`, plus the signals
`quest_started`, `quest_completed` and `changed`.

---

## Notes

- Attaching uses the editor's undo stack, so **Ctrl+Z** detaches it again.
- The dock is a builder, not a live inspector: create/attach once, then edit the `.tres`
  in the Inspector like any other resource.
- Files are overwritten when the same name is used again. Rename the file-name/ID field
  to keep two variants apart.
- Resources are not scanned for a matching node: select an `Enemy` for the Enemy tab and
  an `NPC` for Dialogue/Quest before clicking Attach.
