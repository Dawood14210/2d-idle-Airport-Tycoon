class_name StageQueue
extends Node2D
## A standing queue of passengers in front of one building (decoration).
## airport_view.gd sets the target length from the economy capacities;
## we smooth toward it so queues grow/shrink instead of popping.

const MAX_SLOTS: int = 8
const SLOT_STEP: Vector2 = Vector2(-20.0, 4.0) ## Per-person offset down the line.
## Untyped on purpose (see economy.gd): typed preloads can fail to parse
## during the editor's first scan/import.
const TEXTURES = [
	preload("res://art/passenger_1.png"),
	preload("res://art/passenger_2.png"),
	preload("res://art/passenger_3.png"),
	preload("res://art/passenger_4.png"),
]

var _slots: Array[Sprite2D] = []
var _target: float = 0.0
var _shown: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	for i in MAX_SLOTS:
		var slot := Sprite2D.new()
		slot.texture = TEXTURES[i % TEXTURES.size()] as Texture2D
		slot.hframes = 4
		slot.frame = 0 # standing passengers show frame 0
		slot.offset = Vector2(0.0, -8.0) # origin at the feet (bottom-center)
		slot.visible = false
		add_child(slot)
		_slots.append(slot)


## How many people should be standing here (0..MAX_SLOTS).
func set_target_length(length: int) -> void:
	_target = clampf(float(length), 0.0, float(MAX_SLOTS))


func _process(delta: float) -> void:
	_time += delta
	_shown = lerpf(_shown, _target, minf(delta * 2.5, 1.0))
	var visible_count: int = clampi(int(roundf(_shown)), 0, MAX_SLOTS)
	for i in _slots.size():
		_slots[i].visible = i < visible_count
		var base: Vector2 = SLOT_STEP * float(i)
		base.y += sin(_time * 2.0 + float(i) * 1.3) * 1.2 # gentle idle bob
		_slots[i].position = base


## True if a tap at this world point lands on someone standing here.
func hit_test(point: Vector2) -> bool:
	for slot in _slots:
		if slot.visible and slot.global_position.distance_to(point) <= 16.0:
			return true
	return false
