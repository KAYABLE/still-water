# NPC Guide

How to add characters, merchants, hostile NPCs and quests to *still water*, and how the
pearl economy hangs off them.

Everything below exists in the project today.

---

## 1. How an NPC is put together

`Scenes/NPC/NPC.tscn` + `Scripts/NPC/npc.gd`.

```
NPC (CharacterBody3D, npc.gd)
├── Model/UAL1_Standard/…        the player's DS1 model + AnimationPlayer/Tree
├── CollisionShape3D             the body the player bumps into
├── Hurtbox (Area3D, layer 8)    damaged by the player's weapon
├── Hostility (Node)             health, retaliation, death (see §6)
├── HealthBar                    floating bar, hidden until hit / locked on
└── InteractionZone (Area3D)     detection, prompt text, hold/interact rules
```

`npc.gd` exports:

| Export | Meaning |
|---|---|
| `display_name` | shown in the dialogue speaker line and merchant title |
| `kind` | `STORY` (dialogue box) or `MERCHANT` (merchant menu) |
| `dialogue: DialogueData` | optional shared conversation asset (wins over inline lines) |
| `dialogue_lines: Array[String]` | one page per entry, advanced with **E** |
| `stock: Array[MerchantOffer]` | merchant rows; empty = "Nothing for sale" |
| `is_blacksmith` | adds Reinforce weapon / Upgrade weapon to the merchant menu |
| `quest: QuestData` | optional quest this NPC offers or turns in |
| `gives_quest_on_talk` | start `quest` when the conversation closes |
| `completes_quest_on_talk` | complete `quest` when the conversation closes, if active |

The NPC sits down when the scene loads, stands up when interacted with, faces the
player, opens its UI, then sits back down. Control is handed back as soon as the UI
closes, so the player can walk away while the NPC is still seating itself.

**Runtime behaviour lives in the pipeline, not the NPC:** `InteractionZone` owns
detection and the prompt, `PlayerInteractor` owns targeting, `DialogueBox` /
`MerchantMenu` own presentation. `npc.gd` only reacts to `interacted`.

---

## 2. Add a lore NPC

1. Duplicate `Scenes/NPC/NPC.tscn` → `Scenes/NPC/<name>.tscn`. Duplicating keeps the
   model, skeleton, animation paths, hurtbox and interaction zone wired.
2. On the root set:
   - `display_name` — e.g. `"The Drowned Cantor"`
   - `kind = STORY`
   - `dialogue_lines`, or attach a `dialogue` asset (see `docs/CONTENT_TOOLS.md`)
3. Move the instance into `Scenes/Map/test_map.tscn` (or your real map) and position it.
4. Tune the `InteractionZone` child if needed:
   - radius / shape for how close the player must be,
   - prompt text ("Talk", "Listen", …),
   - whether the interaction needs a hold.
5. Press play. Walk into range: prompt appears → **E** → NPC stands, turns, dialogue
   opens → **E** advances, **Esc** ends the conversation.

The dialogue box hides the HUD (health, stamina, equipment quick-slots, pearl purse)
while it is open, so text never fights the bottom-left slot cluster.

---

## 3. Add a merchant

1. Duplicate `Scenes/NPC/NPC.tscn`, set `display_name`, set `kind = MERCHANT`.
2. Create one `MerchantOffer` resource per row (right-click in FileSystem →
   New Resource → `MerchantOffer`, or duplicate an existing `.tres`). Fields:
   - `item` — any `ItemData` / `EquipmentData` / `SpellData` resource,
   - `price` — **in pearls**.
3. Drag the resources into the root's `stock` array.
4. The menu shows the player's pearl balance, greys out rows that cost more than the
   purse, marks bought rows "sold", and puts the item into the player's `Inventory`.
5. `dialogue_lines` (or a `dialogue` asset) feed the menu's **Talk** service. With no
   lines the Talk entry is disabled.
6. Tick `is_blacksmith` to add **Reinforce weapon** and **Upgrade weapon**. Reinforce
   goes to +10 at +8% damage per level (cost `120 x next level`); upgrade goes to rank 3
   at +15% per rank (cost `400 x next level`). Both are stored on the `WeaponData`, so
   `CombatController` applies the multiplier to every attack with that weapon.

The root view is: **Buy / Sell / Reinforce weapon / Upgrade weapon / Talk / Leave**.
**Sell** lists the player's inventory at half of `ItemData.value` (rounded down, minimum
1 pearl) and clears a sold item out of the loadout if it was the last copy.

Prices are per-merchant data, so the same sword can cost 80 pearls at the ferry and 400
in the sunken market. There is no global price table to update.

---

## 4. Pearls (the currency)

There is exactly one purse, on the player's `Inventory` node (`player.tscn → Inventory`).

| API (`Scripts/Inventory/inventory.gd`) | Use |
|---|---|
| `pearls: int` | current balance, read by the merchant menu |
| `starting_pearls: int` | scene default (500) |
| `add_pearls(amount)` | enemy drops, quest rewards |
| `spend_pearls(amount) -> bool` | merchant purchases; false = cannot afford |

The purse is displayed **bottom-right** by `Scripts/UI/pearl_counter.gd`
(`HUD.tscn → Root/PearlCounter`). When an enemy dies, pearls physically lift out of the
corpse and fly into the icon; the number rolls up as each one lands. You do not need to
call anything for this: `Enemy._award_pearls()` feeds the counter automatically.

Enemies pay on death — `Scripts/Enemies/Enemy.gd` has a `rank` export and a
`pearl_reward` override:

| `rank` | pearls |
|---|---|
| `COMMON` | 12 |
| `ELITE` | 45 |
| `NAMED` | 160 |
| `BOSS` | 600 |

Set `pearl_reward >= 0` on an instance (or in an `EnemyProfile`) to override the tier.

**Farming is intentional:** enemies are in the `resurrectable` group and resting at a
well puts them back, pearls included. NPCs are never added to that group, so a dead
NPC stays dead.

---

## 5. Quests

Implemented as data + a singleton:

- `Scripts/Quests/quest_data.gd` — `QuestData` resource (id, title, summary, objectives,
  pearl reward, item rewards, repeatable).
- `Scripts/Quests/quest_log.gd` — autoload `QuestLog` with `start(quest)`,
  `complete(quest)`, `is_active(quest)`, `is_completed(quest)`, `active_quests()`, and
  `quest_started` / `quest_completed` / `changed` signals.

Author a quest with the **Quest** tab of the Still Water Workshop dock
(the **Workshop** tab on the right side of the editor; see
`docs/CONTENT_TOOLS.md`), attach it to an NPC, then tick:

- `gives_quest_on_talk` — first conversation starts it;
- `completes_quest_on_talk` — a later conversation completes it (pays pearls/items).

Completion is not automatic: with both ticked, a talk completes an active quest first,
otherwise it starts one. Any other world event (a boss dying, an item being found) can
call `QuestLog.complete(quest)` itself.

Rules that keep quests from dead-ending when NPCs are killable:

1. **Quest state lives in `QuestLog`, not in the NPC.** Killing the giver does not erase
   the quest, though nothing currently reassigns a dead giver's turn-in.
2. **Never gate the only copy of a key on a living NPC.** Put the key item in a chest or
   on the corpse if the giver can die.
3. **Fail forward.** If you add a giver-death policy later, give the player another way
   to finish rather than an empty journal entry.

Quest state is in memory only until a save system exists.

---

## 6. Hostile / killable NPCs

Implemented, per-NPC, by composition: `Scripts/NPC/hostility.gd` (`NPCHostility`) sits as
a child of the NPC and adds the combat half to the existing character.

| What it adds | How |
|---|---|
| Health + damage | `max_health`, `attack_damage`, `health_changed` signal |
| Hurtbox | `Hurtbox` child on collision layer 8, target `../Hostility` |
| Retaliation | chases the player, faces, winds up and calls `receive_hit` (blocking works) |
| Lock-on | NPC joins the `enemies` group when provoked; `npc.gd` mirrors `health` |
| Health bar | `EnemyHealthBar` instance pointing at `Hostility` |
| Death | death clip, collisions off, permanent corpse, never resurrected |
| Reward | optional `pearl_reward` (0 by default — people are not loot piñatas) |

### Make any NPC fightable

1. Select an NPC instance.
2. Open its `Hostility` child in the Inspector.
3. Set `max_health`, `attack_damage`, `chase_speed`, `attack_range`, and optionally
   `pearl_reward`.
4. Leave `hostile_on_start` off if the NPC should only turn when attacked. Turn it on
   for a guard that attacks on sight.

The test map ships one: `Scenes/NPC/HostileNPC.tscn` (inherits `NPC.tscn`, sets the
Hostility fields, `hostile_on_start = true`), placed as **Ash Knight** at the west side.

Attacking any NPC — including the merchant — flips it hostile immediately. There is no
mercy/calm-down path yet; a provoked NPC fights until one of you dies.

### The resurrection trap

`Enemy.gd` adds enemies to `resurrectable`, and `WellZone` calls `resurrect()` on rest.
`NPCHostility` deliberately never joins that group, so dead NPCs do not come back.
Do not add NPCs to `resurrectable`.

---

## 7. Checklist for a new NPC

- [ ] Scene duplicated from `NPC.tscn` (keeps model, hurtbox and interaction wiring)
- [ ] `display_name`, `kind`, and either `dialogue` / `dialogue_lines` / `stock` set
- [ ] Placed in the map, `InteractionZone` radius sane, prompt text right
- [ ] Prices in pearls; rank-based pearl payouts on the enemies around them
- [ ] If it should fight: `Hostility` tuned, `hostile_on_start` set as intended
- [ ] If it is a quest giver: `quest` attached, `gives_quest_on_talk` set
- [ ] Did **not** add it to `resurrectable`
- [ ] Test that the purse animates when it dies, if it has `pearl_reward > 0`
