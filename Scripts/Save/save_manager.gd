extends Node

# ==================================================
# SAVE MANAGER (autoload: SaveManager)
#
# One JSON save at user://still_water_save.json.
#
# Save model
# ----------
# - Autosave every few seconds, recording the player's
#   actual position ("wherever the player stands").
# - Event saves when inventory, equipment, quests or
#   pearls change, when resting at a well, and on quit.
# - Checkpoints are wells: touching one stores the
#   well's stand spot. Dying reloads the scene and
#   places the player at that well, or at the map spawn
#   point if no well has been used.
#
# Death is not saved as a standing position: the old
# scene is saved first (so inventory/quest progress is
# kept), then the player is respawned and the save is
# rewritten at the checkpoint.
#
# Not saved yet: which enemies are dead, opened
# shortcuts, world item pickups, and enemy corpses.
# ==================================================

const SAVE_PATH := "user://still_water_save.json"
const SAVE_VERSION := 1
const AUTOSAVE_INTERVAL := 3.0

var _player: Node3D = null
var _scene_path: String = ""
var _map_start: Vector3 = Vector3.ZERO
var _has_map_start: bool = false

var _checkpoint: Vector3 = Vector3.ZERO
var _checkpoint_yaw: float = 0.0
var _checkpoint_scene: String = ""
var _has_checkpoint: bool = false

var _pending_respawn: bool = false
var _save_loaded: bool = false
var _applying: bool = false
var _save_queued: bool = false
var _autosave_timer: float = 0.0


func _ready() -> void:
	# The quit request is saved by hand below, so the window must not
	# close before the write finishes.
	get_tree().auto_accept_quit = false

	var quest_log := get_node_or_null("/root/QuestLog")
	if quest_log != null and quest_log.has_signal(&"changed"):
		quest_log.connect(&"changed", _on_progress_changed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if not _pending_respawn:
			save_now()
		get_tree().quit()


func _process(delta: float) -> void:
	if not _save_loaded or _pending_respawn:
		return

	_autosave_timer += delta
	if _autosave_timer < AUTOSAVE_INTERVAL:
		return
	_autosave_timer = 0.0
	_autosave()


# ==================================================
# REGISTRATION
# ==================================================

## Called by the player at the end of _ready, after its children
## (Inventory, EquipmentController) are ready.
func register_player(player: Node3D) -> void:
	if player == null:
		return

	var scene := _current_scene_path()
	var fresh_player := player != _player
	_player = player

	if scene != _scene_path:
		_scene_path = scene
		_save_loaded = false

	if fresh_player:
		# Captured before a save is applied: this is the map's own
		# starting point, used when a death has no well checkpoint.
		_map_start = player.global_position
		_has_map_start = true
		_save_loaded = false
		_autosave_timer = 0.0

	if _pending_respawn:
		_pending_respawn = false
		# Load progression from the save, then override the body state:
		# death puts the player at a well, not where they fell.
		_load_save(player)
		_respawn(player)
		_save_loaded = true
		_subscribe(player)
		save_now()
		return

	if not _save_loaded:
		var loaded := _load_save(player)
		_save_loaded = true
		if loaded:
			print("SaveManager: loaded ", SAVE_PATH)
		elif not FileAccess.file_exists(SAVE_PATH):
			# First run: start a save at the map spawn so Continue works.
			save_now()

	_subscribe(player)


func _subscribe(player: Node3D) -> void:
	var inventory := player.get_node_or_null(^"Inventory")
	if (
		inventory != null
		and inventory.has_signal(&"changed")
		and not inventory.changed.is_connected(_on_progress_changed)
	):
		inventory.changed.connect(_on_progress_changed)

	var equipment := player.get_node_or_null(^"EquipmentController")
	if (
		equipment != null
		and equipment.has_signal(&"slot_changed")
		and not equipment.slot_changed.is_connected(_on_slot_changed)
	):
		equipment.slot_changed.connect(_on_slot_changed)


# ==================================================
# CHECKPOINTS / DEATH
# ==================================================

## Called by a WellZone when the player interacts with it. Stores the
## stand spot in front of the well and writes immediately.
func set_checkpoint(zone: Node3D) -> void:
	if zone == null:
		return

	var spot: Node3D = null
	if zone.has_method("get_stand_spot"):
		spot = zone.call("get_stand_spot") as Node3D
	var point: Vector3 = spot.global_position if spot != null else zone.global_position

	_checkpoint = _ground_point(zone, point)
	_checkpoint_scene = _scene_path
	_checkpoint_yaw = _player_yaw()
	_has_checkpoint = true

	save_now()


## Called by the death screen's Restart button. The current scene is
## saved one last time so progress survives the reload, then the tree
## restarts and register_player() places the body at the checkpoint.
func respawn() -> void:
	save_now(true)
	_pending_respawn = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().reload_current_scene()


func has_checkpoint() -> bool:
	return _has_checkpoint


# ==================================================
# SAVE
# ==================================================

## Signal adapters, so the 0-argument and 2-argument progress signals
## can both schedule the same save.
func _on_progress_changed() -> void:
	_queue_save()


func _on_slot_changed(_slot: StringName, _item: Resource) -> void:
	_queue_save()


func _queue_save() -> void:
	if _applying or _save_queued:
		return
	_save_queued = true
	# Deferred so a caller that spends pearls and then raises a weapon's
	# level saves the finished state, not the intermediate one.
	call_deferred(&"_flush_save")


func _flush_save() -> void:
	_save_queued = false
	if _applying or _pending_respawn:
		return
	save_now()


func _autosave() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if bool(_player.get("dead")):
		return
	# Only record a position while the body is actually standing.
	if _player is CharacterBody3D and not (_player as CharacterBody3D).is_on_floor():
		return
	if bool(_player.get("input_locked")):
		return
	save_now()


func save_now(allow_dead: bool = false) -> void:
	if _applying:
		return
	if _player == null or not is_instance_valid(_player):
		return
	if not allow_dead and bool(_player.get("dead")):
		return

	var inventory := _player.get_node_or_null(^"Inventory")
	var equipment := _player.get_node_or_null(^"EquipmentController")

	var player_data: Dictionary = {
		"position": _vec_to_array(_player.global_position),
		"yaw": _player_yaw(),
	}
	var health := _player.get_node_or_null(^"PlayerHealth")
	if health != null:
		player_data["health"] = float(health.get("health"))
	var stamina := _player.get_node_or_null(^"PlayerStamina")
	if stamina != null:
		player_data["stamina"] = float(stamina.get("stamina"))

	var inventory_data: Dictionary = {}
	if inventory != null and inventory.has_method("snapshot_state"):
		inventory_data = inventory.call("snapshot_state")

	var equipment_data: Dictionary = {}
	if equipment != null and equipment.has_method("snapshot_state"):
		equipment_data = equipment.call("snapshot_state")

	var data: Dictionary = {
		"version": SAVE_VERSION,
		"scene": _scene_path,
		"player": player_data,
		"checkpoint": _checkpoint_save(),
		"inventory": inventory_data,
		"equipment": equipment_data,
		"weapons": _weapon_save(inventory, equipment),
		"quests": _quest_save(),
	}

	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager: could not write %s (%s)." % [
			SAVE_PATH, error_string(FileAccess.get_open_error()),
		])
		return

	file.store_string(JSON.stringify(data, "\t"))
	file.close()


func _checkpoint_save() -> Variant:
	if not _has_checkpoint:
		return null
	return {
		"position": _vec_to_array(_checkpoint),
		"yaw": _checkpoint_yaw,
		"scene": _checkpoint_scene,
	}


# ==================================================
# LOAD
# ==================================================

func _load_save(player: Node3D) -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		push_warning("SaveManager: save file is not valid JSON.")
		return false

	var data := _as_dict(parsed)
	if int(data.get("version", 0)) != SAVE_VERSION:
		push_warning("SaveManager: save version mismatch, starting fresh.")
		return false
	if String(data.get("scene", "")) != _scene_path:
		# No scene switching yet; a save from another map is left alone.
		return false

	_applying = true

	_apply_checkpoint(data.get("checkpoint", null))

	var inventory := player.get_node_or_null(^"Inventory")
	var inventory_data := _as_dict(data.get("inventory", null))
	if not inventory_data.is_empty() and inventory != null and inventory.has_method("restore_state"):
		inventory.call("restore_state", inventory_data)

	var equipment := player.get_node_or_null(^"EquipmentController")
	var equipment_data := _as_dict(data.get("equipment", null))
	if not equipment_data.is_empty() and equipment != null and equipment.has_method("restore_state"):
		equipment.call("restore_state", equipment_data)

	_apply_weapon_levels(_as_dict(data.get("weapons", {})))
	_apply_quests(data.get("quests", null))
	_apply_player_state(player, _as_dict(data.get("player", {})))

	_applying = false
	return true


func _apply_checkpoint(value: Variant) -> void:
	var checkpoint := _as_dict(value)
	if checkpoint.is_empty():
		return
	_checkpoint = _array_to_vec(checkpoint.get("position", null), _checkpoint)
	_checkpoint_yaw = _number(checkpoint.get("yaw", _checkpoint_yaw), _checkpoint_yaw)
	_checkpoint_scene = String(checkpoint.get("scene", _scene_path))
	_has_checkpoint = true


func _apply_player_state(player: Node3D, data: Dictionary) -> void:
	_place_player(player, _array_to_vec(data.get("position", null), _map_start))
	var yaw := _number(data.get("yaw", _player_yaw()), _player_yaw())
	_face_player(player, yaw)

	var health := player.get_node_or_null(^"PlayerHealth")
	var stamina := player.get_node_or_null(^"PlayerStamina")
	var health_value := _number(data.get("health", 1.0), 1.0)
	if health_value <= 0.0 and health != null:
		health_value = float(health.get("max_health"))
	_restore_vitals(player, health_value, _number(data.get("stamina", 1.0), 1.0))


func _respawn(player: Node3D) -> void:
	var position := _map_start
	var yaw := 0.0

	if _has_checkpoint and _checkpoint_scene == _scene_path:
		position = _checkpoint
		yaw = _checkpoint_yaw

	_place_player(player, position)
	_face_player(player, yaw)
	_fill_vitals(player)


func _place_player(player: Node3D, position: Vector3) -> void:
	player.global_position = position
	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO


func _face_player(player: Node3D, yaw: float) -> void:
	if "target_angle" in player:
		player.set("target_angle", yaw)
	var model := player.get_node_or_null(^"Model")
	if model is Node3D:
		(model as Node3D).rotation.y = yaw
	else:
		player.rotation.y = yaw


func _restore_vitals(player: Node3D, health_value: float, stamina_value: float) -> void:
	var health := player.get_node_or_null(^"PlayerHealth")
	if health != null and health.has_method("restore"):
		var maximum := float(health.get("max_health"))
		health.call("restore", clampf(health_value, 1.0, maximum))

	var stamina := player.get_node_or_null(^"PlayerStamina")
	if stamina != null and stamina.has_method("restore_to"):
		var stamina_max := float(stamina.get("max_stamina"))
		stamina.call("restore_to", clampf(stamina_value, 0.0, stamina_max))


func _fill_vitals(player: Node3D) -> void:
	var health := player.get_node_or_null(^"PlayerHealth")
	var stamina := player.get_node_or_null(^"PlayerStamina")
	var health_value := 1.0
	var stamina_value := 1.0
	if health != null:
		health_value = float(health.get("max_health"))
	if stamina != null:
		stamina_value = float(stamina.get("max_stamina"))
	_restore_vitals(player, health_value, stamina_value)


# ==================================================
# SERIALIZATION HELPERS
# ==================================================

func _weapon_save(inventory: Node, equipment: Node) -> Dictionary:
	var out: Dictionary = {}

	if inventory != null:
		var entries: Variant = inventory.get("entries")
		if entries is Array:
			for entry in entries:
				_remember_weapon(out, entry.item)

	if equipment != null:
		for property in [&"right_slots", &"left_slots", &"spell_slots", &"consumable_slots"]:
			var slots: Variant = equipment.get(property)
			if slots is Array:
				for item in slots:
					_remember_weapon(out, item)

	return out


func _remember_weapon(out: Dictionary, item: Variant) -> void:
	if not (item is WeaponData):
		return
	var weapon := item as WeaponData
	if weapon.resource_path.is_empty():
		return
	out[weapon.resource_path] = {
		"reinforce": weapon.reinforce_level,
		"upgrade": weapon.upgrade_level,
	}


func _apply_weapon_levels(data: Dictionary) -> void:
	for path in data:
		var weapon_path := String(path)
		if weapon_path.is_empty() or not ResourceLoader.exists(weapon_path):
			continue
		var resource := load(weapon_path)
		if not (resource is WeaponData):
			continue
		var entry := _as_dict(data[path])
		var weapon := resource as WeaponData
		weapon.reinforce_level = clampi(int(entry.get("reinforce", 0)), 0, 10)
		weapon.upgrade_level = clampi(int(entry.get("upgrade", 0)), 0, 3)


func _quest_save() -> Dictionary:
	var active: Array = []
	var completed: Array = []

	var quest_log := get_node_or_null("/root/QuestLog")
	if quest_log != null:
		for quest in quest_log.call("active_quests"):
			if quest != null and not quest.resource_path.is_empty():
				active.append(quest.resource_path)
		for key in quest_log.call("completed_keys"):
			completed.append(String(key))

	return {"active": active, "completed": completed}


func _apply_quests(value: Variant) -> void:
	var quest_log := get_node_or_null("/root/QuestLog")
	if quest_log == null:
		return

	var data := _as_dict(value)
	var active: Array[QuestData] = []
	for path in _as_array(data.get("active", [])):
		var resource_path := String(path)
		if resource_path.is_empty() or not ResourceLoader.exists(resource_path):
			continue
		var resource := load(resource_path)
		if resource is QuestData:
			active.append(resource as QuestData)

	var completed: Array[StringName] = []
	for key in _as_array(data.get("completed", [])):
		completed.append(StringName(String(key)))

	quest_log.call("restore", active, completed)


func _current_scene_path() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	return scene.scene_file_path


func _player_yaw() -> float:
	if _player == null or not is_instance_valid(_player):
		return 0.0
	var target: Variant = _player.get("target_angle")
	if typeof(target) == TYPE_FLOAT:
		return float(target)
	var model := _player.get_node_or_null(^"Model")
	if model is Node3D:
		return (model as Node3D).rotation.y
	return _player.rotation.y


func _ground_point(source: Node3D, point: Vector3) -> Vector3:
	if source == null:
		return point
	var space := source.get_world_3d().direct_space_state
	if space == null:
		return point

	var query := PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 2.0,
		point + Vector3.DOWN * 4.0,
		1
	)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return point
	var hit_position: Vector3 = hit.get("position", point)
	return hit_position + Vector3.UP * 0.05


func _vec_to_array(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


func _array_to_vec(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and value.size() >= 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _number(value: Variant, fallback: float) -> float:
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	return fallback


func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value
	return {}


func _as_array(value: Variant) -> Array:
	if value is Array:
		return value
	return []
