extends Node
## GameState (autoload): what the player OWNS — stage levels and planes.
## Economy reads this; the UI never touches money directly.
## Stage 3's SaveManager will serialize these two dictionaries to JSON.

signal levels_changed
signal fleet_changed

## StringName -> int. A stage with no entry is level 1 (see get_level),
## so a brand-new game needs no setup code.
var levels: Dictionary = {}

## StringName -> int. The player starts with one propeller plane.
var owned_planes: Dictionary = {&"propeller": 1}


func get_level(stage_id: StringName) -> int:
	return int(levels.get(stage_id, 1))


func add_level(stage_id: StringName) -> int:
	var new_level: int = get_level(stage_id) + 1
	levels[stage_id] = new_level
	levels_changed.emit()
	return new_level


func get_plane_count(plane_id: StringName) -> int:
	return int(owned_planes.get(plane_id, 0))


## Stage 3 (buying planes) will call this; Stage 1 already uses the count.
func add_plane(plane_id: StringName) -> void:
	owned_planes[plane_id] = get_plane_count(plane_id) + 1
	fleet_changed.emit()
