extends Node2D
## Stage 2 airport scene: ground, runway, buildings, queues, walking
## passengers, one plane and the red bottleneck marker.
## Everything here is DECORATION. Income comes only from the Economy
## autoload; queue lengths and walker counts merely mirror its numbers
## so the player can SEE where the jam is. Built in code (like the HUD)
## so the scene file stays tiny and positions live in one place.

## Preloaded art. Deliberately untyped: a typed preload can fail to parse
## while the editor is still doing its first import/scan (see economy.gd).
const TILE = preload("res://art/ground_tile.png")
const DESK_TEX = preload("res://art/desk_checkin.png")
const SECURITY_TEX = preload("res://art/security_lane.png")
const GATE_TEX = preload("res://art/gate.png")
const WALKER_TEXTURES = [
	preload("res://art/passenger_1.png"),
	preload("res://art/passenger_2.png"),
	preload("res://art/passenger_3.png"),
	preload("res://art/passenger_4.png"),
]

const TILE_PX: int = 16
const COLS: int = 45 # 720 / 16 — ground covers the whole portrait screen
const ROWS: int = 80 # 1280 / 16
const MAX_WALKERS: int = 48
const POOL_INTERVAL: float = 0.3 # seconds between queue/walker refreshes
const BUILDING_Y: float = 470.0
const CHECKIN_POS: Vector2 = Vector2(150, BUILDING_Y)
const SECURITY_POS: Vector2 = Vector2(360, BUILDING_Y)
const GATE_POS: Vector2 = Vector2(570, BUILDING_Y)
const MARKER_POSITIONS: Dictionary = {
	&"checkin": Vector2(150, 398),
	&"security": Vector2(360, 384),
	&"boarding": Vector2(570, 384),
}

var _queues: Dictionary = {} # StringName -> StageQueue
var _walkers: Array[PassengerWalker] = []
var _plane: Sprite2D
var _marker: Polygon2D
var _bottleneck: StringName = &"checkin"
var _time: float = 0.0
var _pool_timer: float = 0.0


func _ready() -> void:
	_build_ground()
	_build_decor()
	_build_buildings()
	_build_labels()
	_queues[&"checkin"] = _make_queue(Vector2(112, 498))
	_queues[&"security"] = _make_queue(Vector2(322, 508))
	_queues[&"boarding"] = _make_queue(Vector2(532, 508))
	_build_walkers()
	_build_plane()
	_build_marker()
	_bottleneck = Economy.bottleneck_stage()
	Economy.upgrades_changed.connect(_on_upgrades_changed)
	_refresh_queues()
	_adjust_walkers()


func _process(delta: float) -> void:
	_time += delta
	_update_marker()
	_pool_timer -= delta
	if _pool_timer <= 0.0:
		_pool_timer = POOL_INTERVAL
		_refresh_queues()
		_adjust_walkers()


func _on_upgrades_changed() -> void:
	_bottleneck = Economy.bottleneck_stage()


# --- Ground (TileMapLayer) -----------------------------------------------------

func _build_ground() -> void:
	var layer := TileMapLayer.new()
	var tileset := TileSet.new()
	var source := TileSetAtlasSource.new()
	source.texture = TILE
	source.texture_region_size = Vector2i(TILE_PX, TILE_PX)
	source.create_tile(Vector2i.ZERO)
	tileset.add_source(source, 0)
	layer.tile_set = tileset
	for y in ROWS:
		for x in COLS:
			layer.set_cell(Vector2i(x, y), 0, Vector2i.ZERO)
	add_child(layer)


func _build_decor() -> void:
	# Apron: light pavement the buildings and the plane stand on.
	add_child(_make_rect(Vector2(24, 428), Vector2(672, 332), Color(0.63, 0.64, 0.67)))
	# Taxiway strip from the apron down to the runway.
	add_child(_make_rect(Vector2(580, 700), Vector2(56, 90), Color(0.45, 0.46, 0.5)))
	# Runway along the bottom of the visible band, with centre-line dashes.
	add_child(_make_rect(Vector2(-8, 756), Vector2(736, 66), Color(0.23, 0.23, 0.26)))
	for x in range(16, 720, 56):
		add_child(_make_rect(Vector2(x, 786), Vector2(30, 5), Color(0.92, 0.92, 0.9)))


func _make_rect(pos: Vector2, size: Vector2, color: Color) -> Polygon2D:
	var rect := Polygon2D.new()
	rect.polygon = PackedVector2Array([
		pos,
		pos + Vector2(size.x, 0.0),
		pos + size,
		pos + Vector2(0.0, size.y),
	])
	rect.color = color
	return rect


# --- Buildings, labels and queues ----------------------------------------------

func _build_buildings() -> void:
	_make_building(CHECKIN_POS, DESK_TEX)
	_make_building(SECURITY_POS, SECURITY_TEX)
	_make_building(GATE_POS, GATE_TEX)


func _make_building(pos: Vector2, tex: Texture2D) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.position = pos
	add_child(sprite)


## Building name tags: plain Labels on a CanvasLayer (not Label2D — the
## analyzer in some 4.8 states doesn't resolve it). The design size is a
## fixed 720x1280 and canvas coords share the world's origin, so the tags
## sit exactly over their buildings at any window size.
func _build_labels() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_make_label(layer, CHECKIN_POS, DESK_TEX, "Check-in")
	_make_label(layer, SECURITY_POS, SECURITY_TEX, "Security")
	_make_label(layer, GATE_POS, GATE_TEX, "Boarding")


func _make_label(layer: CanvasLayer, pos: Vector2, tex: Texture2D, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 5)
	label.size = Vector2(160, 28)
	label.position = Vector2(pos.x - 80.0, pos.y - float(tex.get_height()) * 0.5 - 34.0)
	layer.add_child(label)


func _make_queue(origin: Vector2) -> StageQueue:
	var queue := StageQueue.new()
	queue.position = origin
	add_child(queue)
	return queue


func _refresh_queues() -> void:
	var cap_checkin: float = Economy.capacity_of(&"checkin")
	var cap_security: float = Economy.capacity_of(&"security")
	var cap_boarding: float = Economy.capacity_of(&"boarding")
	var cap_fleet: float = Economy.capacity_of(&"fleet")
	_set_queue_target(&"checkin", _queue_len(cap_checkin * 1.15, cap_checkin, &"checkin"))
	_set_queue_target(&"security", _queue_len(cap_checkin, cap_security, &"security"))
	# At the gate, passengers wait for a free boarding lane AND a plane.
	var gate_service: float = minf(cap_boarding, cap_fleet)
	_set_queue_target(&"boarding", _queue_len(cap_security, gate_service, &"boarding"))


func _queue_len(inflow: float, service: float, stage_id: StringName) -> int:
	# Visual only: the queue grows when inflow beats service; the current
	# bottleneck gets a few extra people so the jam reads at a glance.
	var length: int = 1 + int(roundf(maxf(inflow - service, 0.0) * 18.0))
	if stage_id == _bottleneck:
		length += 3
	return clampi(length, 1, StageQueue.MAX_SLOTS)


func _set_queue_target(stage_id: StringName, length: int) -> void:
	var queue: StageQueue = _queues.get(stage_id) as StageQueue
	if queue != null:
		queue.set_target_length(length)


# --- Walking passengers (pooled PathFollow2D on one Path2D) --------------------

func _build_walkers() -> void:
	var path := Path2D.new()
	var curve := Curve2D.new()
	var points: Array[Vector2] = [
		Vector2(-20, 600), # entrance, off the left edge
		Vector2(90, 560),
		Vector2(170, 528), # past check-in
		Vector2(300, 552),
		Vector2(390, 528), # past security
		Vector2(510, 552),
		Vector2(585, 590),
		Vector2(612, 652), # arrive at the plane stand and "board"
	]
	for point in points:
		curve.add_point(point)
	path.curve = curve
	add_child(path)
	for i in MAX_WALKERS:
		var walker := PassengerWalker.new()
		var sprite := Sprite2D.new()
		sprite.texture = WALKER_TEXTURES[i % WALKER_TEXTURES.size()] as Texture2D
		sprite.hframes = 4
		sprite.vframes = 1
		walker.add_child(sprite)
		path.add_child(walker)
		_walkers.append(walker)


func _adjust_walkers() -> void:
	# More flow through the airport = more people walking (capped by the pool).
	var flow: float = Economy.capacity_of(Economy.bottleneck_stage())
	var target: int = clampi(int(roundf(flow * 26.0)) + 4, 4, MAX_WALKERS)
	var active_count: int = 0
	for walker in _walkers:
		if walker.active:
			active_count += 1
	for walker in _walkers:
		if active_count >= target:
			break
		if not walker.active:
			walker.activate(WALKER_TEXTURES[randi() % WALKER_TEXTURES.size()] as Texture2D)
			active_count += 1


# --- Plane and bottleneck marker -----------------------------------------------

func _build_plane() -> void:
	_plane = AirportPlane.new()
	add_child(_plane)


func _build_marker() -> void:
	_marker = Polygon2D.new()
	_marker.polygon = PackedVector2Array([Vector2(-15, 0), Vector2(15, 0), Vector2(0, 22)])
	_marker.color = Color(0.92, 0.2, 0.2)
	add_child(_marker)


func _update_marker() -> void:
	var base_pos: Vector2
	if _bottleneck == &"fleet":
		base_pos = _plane.position + Vector2(0, -66) # rides above the plane
	else:
		base_pos = MARKER_POSITIONS.get(_bottleneck, Vector2(360, 400))
	_marker.position = base_pos + Vector2(0.0, sin(_time * 4.0) * 5.0)
