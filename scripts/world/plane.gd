class_name AirportPlane
extends Sprite2D
## The single Stage-2 plane (decoration — income comes from Economy).
## Loops: parked at the stand -> taxi to runway -> take-off -> landing
## roll-out -> taxi back. The art faces right, so it never flies backwards.
## Stage 3 replaces this with one plane per owned aircraft.

const STAND_POS: Vector2 = Vector2(606, 678)
const TAXI_POS: Vector2 = Vector2(648, 788)
const TAKEOFF_POS: Vector2 = Vector2(900, 545)
const APPROACH_POS: Vector2 = Vector2(-90, 330)
const TOUCHDOWN_POS: Vector2 = Vector2(250, 784)
const ROLLOUT_POS: Vector2 = Vector2(520, 788)


func _ready() -> void:
	var data: PlaneData = Economy.get_plane_data(&"propeller")
	if data != null and data.texture != null:
		texture = data.texture
	else:
		texture = preload("res://art/plane_propeller.png")
	position = STAND_POS
	_run_cycle()


func _run_cycle() -> void:
	while true:
		await get_tree().create_timer(3.0).timeout # parked: boarding
		await _fly_to(TAXI_POS, 1.1) # taxi down to the runway
		await _takeoff()
		await get_tree().create_timer(1.2).timeout # empty sky for a moment
		await _landing()
		await _fly_to(STAND_POS, 1.3) # taxi back to the stand


func _fly_to(target: Vector2, duration: float) -> void:
	var tween: Tween = create_tween()
	tween.tween_property(self, "position", target, duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _takeoff() -> void:
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "position", TAKEOFF_POS, 1.7) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(self, "rotation", deg_to_rad(-9.0), 1.7) # nose up
	await tween.finished
	rotation = 0.0


func _landing() -> void:
	position = APPROACH_POS
	rotation = deg_to_rad(8.0) # nose down on approach
	var approach: Tween = create_tween()
	approach.set_parallel(true)
	approach.tween_property(self, "position", TOUCHDOWN_POS, 1.8) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	approach.tween_property(self, "rotation", 0.0, 1.8) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await approach.finished
	await _fly_to(ROLLOUT_POS, 1.6) # roll out and slow down
