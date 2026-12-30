extends Node2D
## Stage 3 airport scene: ground, runway, buildings, queues, walking
## passengers, the visible fleet at its stands, manager figures, tap
## interaction and the red bottleneck marker.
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
const CAFE_TEX = preload("res://art/cafe.png")
const TOWER_TEX = preload("res://art/tower.png")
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
## Buildings anchor at their bottom-center (their feet sit on this line).
const CHECKIN_POS: Vector2 = Vector2(150, 486)
const SECURITY_POS: Vector2 = Vector2(360, 494)
const GATE_POS: Vector2 = Vector2(570, 494)
const CAFE_POS: Vector2 = Vector2(660, 494)
const TOWER_POS: Vector2 = Vector2(52, 494)
## Where planes park: two rows of four stands on the apron (Stage 3).
## Only as many are used as there are owned planes (capped at 8 shown).
# Upper row first: the first planes bought are the ones most likely to be
# visible above the bottom UI panel.
const STAND_POSITIONS: Array[Vector2] = [
	Vector2(104, 604), Vector2(250, 604), Vector2(396, 604), Vector2(542, 604),
	Vector2(104, 688), Vector2(250, 688), Vector2(396, 688), Vector2(542, 688),
]
const MANAGER_OFFSETS: Dictionary = {
	&"checkin": Vector2(186, 490),
	&"security": Vector2(396, 494),
	&"boarding": Vector2(606, 494),
	&"fleet": Vector2(148, 714),
}
const TAP_RADIUS: float = 18.0
const MARKER_POSITIONS: Dictionary = {
	&"checkin": Vector2(150, 398),
	&"security": Vector2(360, 384),
	&"boarding": Vector2(570, 384),
}

var _queues: Dictionary = {} # StringName -> StageQueue
var _walkers: Array[PassengerWalker] = []
var _plane_nodes: Array[AirportPlane] = [] # visual fleet, rebuilt on purchase
var _marker: Polygon2D
var _manager_nodes: Dictionary = {} # StringName -> Sprite2D
var _fleet_signature: int = -1 # total planes last rebuilt for (-1 = never)
var _bottleneck: StringName = &"checkin"
var _time: float = 0.0
var _pool_timer: float = 0.0


func _ready() -> void:
	y_sort_enabled = true # things lower on screen draw in front
	_build_ground()
	_build_decor()
	_build_buildings()
	_build_labels()
	_queues[&"checkin"] = _make_queue(Vector2(112, 498))
	_queues[&"security"] = _make_queue(Vector2(322, 508))
	_queues[&"boarding"] = _make_queue(Vector2(532, 508))
	_build_walkers()
	_rebuild_fleet()
	_build_managers()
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
	_rebuild_fleet()
	_refresh_manager_visibility()


func _unhandled_input(event: InputEvent) -> void:
	# Tap a passenger (mouse click or touch) to earn one fare — spec §8.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_try_tap_at(get_global_mouse_position())
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			var world_point: Vector2 = get_global_transform_with_canvas().affine_inverse() * st.position
			_try_tap_at(world_point)


func _try_tap_at(point: Vector2) -> void:
	for queue_value in _queues.values():
		var queue := queue_value as StageQueue
		if queue != null and queue.hit_test(point):
			Economy.try_tap()
			return
	for walker in _walkers:
		if walker.active and walker.global_position.distance_to(point) <= TAP_RADIUS:
			Economy.try_tap()
			return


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
	_make_building(TOWER_POS, TOWER_TEX)
	_make_building(CHECKIN_POS, DESK_TEX)
	_make_building(SECURITY_POS, SECURITY_TEX)
	_make_building(GATE_POS, GATE_TEX)
	_make_building(CAFE_POS, CAFE_TEX) # decorative until Stage 4


func _make_building(pos: Vector2, tex: Texture2D) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.centered = false # origin top-left; we place by bottom-center
	sprite.position = pos - Vector2(float(tex.get_width()) * 0.5, float(tex.get_height()))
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
	_make_label(layer, CAFE_POS, CAFE_TEX, "Cafe")
	_make_label(layer, TOWER_POS, TOWER_TEX, "Tower")


func _make_label(layer: CanvasLayer, pos: Vector2, tex: Texture2D, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 5)
	label.size = Vector2(160, 28)
	label.position = Vector2(pos.x - 80.0, pos.y - float(tex.get_height()) - 36.0)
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
		Vector2(-20, 606), # entrance, off the left edge
		Vector2(90, 566),
		Vector2(170, 534), # past check-in
		Vector2(300, 558),
		Vector2(390, 534), # past security
		Vector2(510, 558),
		Vector2(585, 596),
		Vector2(612, 658), # arrive at the plane stand and "board"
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

## Rebuilds the visual fleet: one plane sprite per owned plane (max 8
## shown), parked at consecutive stands, take-offs staggered.
func _rebuild_fleet() -> void:
	# Only rebuild when the plane COUNT changed; a stage upgrade shouldn't
	# restart every plane's take-off cycle.
	var signature: int = GameState.total_plane_count()
	if signature == _fleet_signature:
		return
	_fleet_signature = signature
	for plane in _plane_nodes:
		plane.queue_free()
	_plane_nodes.clear()
	var index: int = 0
	for plane_id in Economy.plane_ids():
		for i in GameState.get_plane_count(plane_id):
			if index >= STAND_POSITIONS.size():
				return
			var plane := AirportPlane.new()
			plane.plane_id = plane_id
			plane.stand_pos = STAND_POSITIONS[index]
			plane.initial_delay = float(index) * 0.7
			add_child(plane)
			_plane_nodes.append(plane)
			index += 1


func _build_managers() -> void:
	for stage_id in MANAGER_OFFSETS.keys():
		var sprite := Sprite2D.new()
		sprite.texture = WALKER_TEXTURES[3] as Texture2D # gold-tinted manager figure
		sprite.modulate = Color(1.0, 0.85, 0.35)
		sprite.hframes = 4
		sprite.frame = 0 # standing figure: single frame, not the whole strip
		sprite.offset = Vector2(0.0, -8.0) # origin at the feet (bottom-center)
		sprite.scale = Vector2(2, 2) # whole-number scale only
		sprite.position = MANAGER_OFFSETS[stage_id] as Vector2
		sprite.visible = false
		add_child(sprite)
		_manager_nodes[stage_id] = sprite
	_refresh_manager_visibility()


func _refresh_manager_visibility() -> void:
	for stage_id in _manager_nodes.keys():
		var sprite := _manager_nodes[stage_id] as Sprite2D
		if sprite != null:
			sprite.visible = GameState.has_manager(stage_id)


func _build_marker() -> void:
	_marker = Polygon2D.new()
	_marker.polygon = PackedVector2Array([Vector2(-15, 0), Vector2(15, 0), Vector2(0, 22)])
	_marker.color = Color(0.92, 0.2, 0.2)
	add_child(_marker)


func _update_marker() -> void:
	var base_pos: Vector2
	if _bottleneck == &"fleet":
		var anchor: Vector2 = STAND_POSITIONS[0]
		if not _plane_nodes.is_empty():
			anchor = _plane_nodes[0].position
		base_pos = anchor + Vector2(0, -66) # rides above the first plane
	else:
		base_pos = MARKER_POSITIONS.get(_bottleneck, Vector2(360, 400))
	_marker.position = base_pos + Vector2(0.0, sin(_time * 4.0) * 5.0)
