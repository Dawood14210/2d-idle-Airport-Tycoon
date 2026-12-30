extends Node
## GameState (autoload): what the player OWNS — stage levels, planes,
## stands and managers. Economy reads this; the UI never touches money.
## SaveManager serializes these dictionaries to JSON (Stage 3).

signal levels_changed
signal fleet_changed
signal stands_changed
signal managers_changed

## StringName -> int. A stage with no entry is level 1 (see get_level),
## so a brand-new game needs no setup code.
var levels: Dictionary = {}

## StringName -> int. The player starts with one propeller plane.
var owned_planes: Dictionary = {&"propeller": 1}

## Plane stands owned. Every plane needs one; start with a single stand.
var stands: int = 1

## StringName -> bool. A hired manager doubles its stage's capacity.
var managers: Dictionary = {}

## Bought in Stage 4; wide-body jets need it. Saved from day one.
var second_runway: bool = false


func get_level(stage_id: StringName) -> int:
	return int(levels.get(stage_id, 1))


func add_level(stage_id: StringName) -> int:
	var new_level: int = get_level(stage_id) + 1
	levels[stage_id] = new_level
	levels_changed.emit()
	return new_level


func get_plane_count(plane_id: StringName) -> int:
	return int(owned_planes.get(plane_id, 0))


func total_plane_count() -> int:
	var total: int = 0
	for key in owned_planes.keys():
		total += int(owned_planes[key])
	return total


func add_plane(plane_id: StringName) -> void:
	owned_planes[plane_id] = get_plane_count(plane_id) + 1
	fleet_changed.emit()


func get_stand_count() -> int:
	return stands


func free_stands() -> int:
	return stands - total_plane_count()


func add_stand() -> void:
	stands += 1
	stands_changed.emit()


func has_manager(stage_id: StringName) -> bool:
	return bool(managers.get(stage_id, false))


func set_manager(stage_id: StringName) -> void:
	managers[stage_id] = true
	managers_changed.emit()


func has_second_runway() -> bool:
	return second_runway


## Replaces everything with loaded save data (called by SaveManager).
## The dictionaries come from JSON, so their keys are Strings — convert
## them back to the StringNames used everywhere else.
func apply_save(
		new_levels: Dictionary, new_planes: Dictionary, stand_count: int,
		new_managers: Dictionary, runway: bool) -> void:
	levels = _to_stringname_int_dict(new_levels)
	owned_planes = _to_stringname_int_dict(new_planes)
	stands = maxi(stand_count, 1)
	managers = {}
	for key in new_managers.keys():
		managers[StringName(key)] = bool(new_managers[key])
	second_runway = runway
	levels_changed.emit()
	fleet_changed.emit()
	stands_changed.emit()
	managers_changed.emit()


func _to_stringname_int_dict(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in source.keys():
		result[StringName(key)] = int(source[key])
	return result
