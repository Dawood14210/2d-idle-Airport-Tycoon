class_name PassengerWalker
extends PathFollow2D
## One pooled walking passenger (pure decoration — income never depends
## on these). airport_view.gd owns the pool and decides how many walk.
## This script just walks along the path and cycles the walk frames.

const FRAME_PX: float = 9.0 ## Walk one animation frame every N pixels.
const FADE_PX: float = 30.0 ## Fade in/out over the first/last N pixels.

var active: bool = false

var _sprite: Sprite2D
var _speed: float = 58.0
var _path_length: float = 0.0
var _frame_accum: float = 0.0


func _ready() -> void:
	loop = false
	_sprite = get_child(0) as Sprite2D
	var path: Path2D = get_parent() as Path2D
	if path != null and path.curve != null:
		_path_length = path.curve.get_baked_length()
	visible = false


func activate(texture: Texture2D) -> void:
	active = true
	visible = true
	progress = 0.0
	_frame_accum = 0.0
	_speed = randf_range(48.0, 70.0)
	if _sprite != null:
		_sprite.texture = texture
		_sprite.frame = 0
		_sprite.modulate.a = 0.0


func deactivate() -> void:
	active = false
	visible = false


func _process(delta: float) -> void:
	if not active:
		return
	var step: float = _speed * delta
	progress += step
	_frame_accum += step
	if _frame_accum >= FRAME_PX:
		_frame_accum = 0.0
		_sprite.frame = (_sprite.frame + 1) % _sprite.hframes
	# PathFollow2D turns with the path; counter-rotate to stay upright.
	_sprite.rotation = -rotation
	# Fade in at the entrance and out at the plane door.
	var fade: float = clampf(minf(progress, _path_length - progress) / FADE_PX, 0.0, 1.0)
	_sprite.modulate.a = fade
	if progress >= _path_length - 1.0:
		deactivate()
