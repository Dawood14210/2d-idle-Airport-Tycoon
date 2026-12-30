extends Node
## Economy (autoload): ALL money math. No UI, no visuals.
## Numbers come from data/*.tres, ownership from GameState.
## income_per_sec = min(check-in, security, boarding, fleet) * fare * bonuses

signal money_changed
signal upgrades_changed

const STAGE_PATHS: Array[String] = [
	"res://data/stages/checkin.tres",
	"res://data/stages/security.tres",
	"res://data/stages/boarding.tres",
]
const PLANE_PATHS: Array[String] = [
	"res://data/planes/propeller.tres",
	"res://data/planes/regional.tres",
	"res://data/planes/narrowbody.tres",
	"res://data/planes/widebody.tres",
]
const CITY_PATH: String = "res://data/cities/skardu.tres"
## At these levels capacity doubles again (x2, then x4, then x8 total).
const MILESTONE_LEVELS: Array[int] = [25, 50, 100]
const FLEET_ID: StringName = &"fleet"

var money: float = 0.0
## Total earned. Prestige stars (Stage 5) are calculated from this,
## so we track it from day one instead of migrating the save later.
var lifetime_earnings: float = 0.0

var _stages: Dictionary = {} # StringName -> StageData
var _planes: Dictionary = {} # StringName -> PlaneData
## Stage ids whose .tres failed to load. Remembered so we report the
## problem once at startup instead of spamming Output every frame.
var _failed_stages: Dictionary = {} # StringName -> bool
var _stage_ids: Array[StringName] = [&"checkin", &"security", &"boarding"]
var _base_fare: float = 5.0


func _ready() -> void:
	_load_data()
	GameState.levels_changed.connect(_on_upgrades_changed)
	GameState.fleet_changed.connect(_on_upgrades_changed)


func _process(delta: float) -> void:
	var earned: float = income_per_second() * delta
	money += earned
	lifetime_earnings += earned
	money_changed.emit()


func _on_upgrades_changed() -> void:
	upgrades_changed.emit()


# --- Capacities (passengers per second) ------------------------------------

## Capacity at ANY level, so the UI can preview "0.4 -> 0.5 pax/s".
## capacity = base_rate * level, doubled at each milestone level.
func capacity_at_level(stage_id: StringName, level: int) -> float:
	var data: StageData = get_stage_data(stage_id)
	if data == null:
		# get_stage_data already reported the missing file once. Returning
		# 0.0 keeps the game alive (at $0 income) instead of crashing.
		return 0.0
	return data.base_rate * float(level) * _milestone_multiplier(level)


func stage_capacity(stage_id: StringName) -> float:
	return capacity_at_level(stage_id, GameState.get_level(stage_id))


## Fleet capacity = sum over plane types of (owned x passengers/sec).
func fleet_capacity() -> float:
	var total: float = 0.0
	for key in _planes.keys():
		var plane_id: StringName = StringName(key)
		var plane: PlaneData = _planes[plane_id] as PlaneData
		total += plane.passengers_per_sec * float(GameState.get_plane_count(plane_id))
	return total


## One door for all four stages, so the bottleneck check stays simple.
func capacity_of(stage_id: StringName) -> float:
	if stage_id == FLEET_ID:
		return fleet_capacity()
	return stage_capacity(stage_id)


## The slowest stage. Ties keep the earlier stage (check-in wins ties).
func bottleneck_stage() -> StringName:
	var best_id: StringName = &"checkin"
	var best_value: float = capacity_of(best_id)
	var others: Array = [&"security", &"boarding", FLEET_ID]
	for key in others:
		var stage_id: StringName = StringName(key)
		var value: float = capacity_of(stage_id)
		if value < best_value:
			best_value = value
			best_id = stage_id
	return best_id


# --- Fare and income ---------------------------------------------------------

## Average fare multiplier across the whole fleet (1 propeller = x1).
func average_fare_multiplier() -> float:
	# Named plane_total, not total_planes: that would shadow the
	# total_planes() function below (Godot warns about shadowing).
	var plane_total: int = 0
	var weighted: float = 0.0
	for key in _planes.keys():
		var plane_id: StringName = StringName(key)
		var plane: PlaneData = _planes[plane_id] as PlaneData
		var count: int = GameState.get_plane_count(plane_id)
		plane_total += count
		weighted += plane.fare_multiplier * float(count)
	if plane_total == 0:
		return 1.0
	return weighted / float(plane_total)


## fare = base_fare x average plane multiplier.
## (Stage 4's baggage belt will multiply in here too.)
func current_fare() -> float:
	return _base_fare * average_fare_multiplier()


## Cafe (Stage 4) and prestige stars (Stage 5) multiply in here.
func bonus_multiplier() -> float:
	return 1.0


func income_per_second() -> float:
	return capacity_of(bottleneck_stage()) * current_fare() * bonus_multiplier()


# --- Upgrades ------------------------------------------------------------------

## cost = base_cost x growth ^ (current_level - 1). Level 1 pays base_cost.
func upgrade_cost(stage_id: StringName) -> float:
	var data: StageData = get_stage_data(stage_id)
	if data == null:
		return 0.0 # see capacity_at_level: missing data must never crash
	var levels_bought: int = GameState.get_level(stage_id) - 1
	return data.base_cost * pow(data.cost_growth, float(levels_bought))


func can_afford(cost: float) -> bool:
	return money >= cost


## Buys one level if affordable. Levels live in GameState; this only
## moves the money and asks GameState. Returns true when it worked.
func try_upgrade(stage_id: StringName) -> bool:
	var cost: float = upgrade_cost(stage_id)
	if money < cost:
		return false
	money -= cost
	GameState.add_level(stage_id)
	return true


# --- Accessors for the UI ------------------------------------------------------

func get_stage_data(stage_id: StringName) -> StageData:
	if _stages.has(stage_id):
		return _stages[stage_id] as StageData
	if _failed_stages.has(stage_id):
		return null # already reported once when loading failed
	# Fallback: load by the conventional path and cache it under the
	# requested id. Covers any case where _load_data missed this stage.
	var path: String = "res://data/stages/%s.tres" % String(stage_id)
	var data: StageData = load(path) as StageData
	if data != null:
		_stages[stage_id] = data
		return data
	_failed_stages[stage_id] = true
	push_error("Economy: no stage data for '%s' (tried %s)." % [String(stage_id), path])
	return null


func get_plane_data(plane_id: StringName) -> PlaneData:
	return _planes.get(plane_id) as PlaneData


func stage_ids() -> Array[StringName]:
	return _stage_ids


func stage_display_name(stage_id: StringName) -> String:
	if stage_id == FLEET_ID:
		return "Fleet"
	var data: StageData = get_stage_data(stage_id)
	if data == null:
		return String(stage_id) # show the raw id rather than crash
	return data.display_name


func total_planes() -> int:
	var total: int = 0
	for key in _planes.keys():
		total += GameState.get_plane_count(StringName(key))
	return total


# --- Helpers -------------------------------------------------------------------

func _milestone_multiplier(level: int) -> float:
	var multiplier: float = 1.0
	for i in MILESTONE_LEVELS.size():
		var milestone: int = MILESTONE_LEVELS[i]
		if level >= milestone:
			multiplier *= 2.0
	return multiplier


func _load_data() -> void:
	for i in STAGE_PATHS.size():
		var path: String = STAGE_PATHS[i]
		var data: StageData = load(path) as StageData
		if data == null:
			# Do NOT swallow this silently (that used to become a Nil crash
			# in the HUD). Report it once, remember it, move on.
			var failed_id: StringName = StringName(path.get_file().get_basename())
			_failed_stages[failed_id] = true
			var message: String = "Economy: could not load stage data from '%s'." % path
			message += " If you just switched Godot versions, let the editor finish"
			message += " importing and run again (or delete the .godot folder and reopen)."
			push_error(message)
		else:
			_stages[data.stage_id] = data
	for i in PLANE_PATHS.size():
		var plane: PlaneData = load(PLANE_PATHS[i]) as PlaneData
		if plane == null:
			push_error("Economy: could not load plane data from '%s'." % PLANE_PATHS[i])
		else:
			_planes[plane.plane_id] = plane
	var city: CityData = load(CITY_PATH) as CityData
	if city == null:
		push_error("Economy: could not load city data from '%s'; using default fare $5." % CITY_PATH)
	else:
		_base_fare = city.base_fare


## 950 -> "950", 1234 -> "1.2K", 3400000 -> "3.4M". Every label uses this.
## Not static on purpose: the HUD calls it on the Economy autoload instance,
## and Godot 4.4+ warns (STATIC_CALLED_ON_INSTANCE) when a static function
## is called through an instance.
func format_amount(amount: float) -> String:
	var value: float = absf(amount)
	var units: Array[String] = ["", "K", "M", "B", "T", "Qa", "Qi"]
	var unit_index: int = 0
	while value >= 1000.0 and unit_index < units.size() - 1:
		value /= 1000.0
		unit_index += 1
	var prefix: String = "-" if amount < 0.0 else ""
	if unit_index == 0:
		return prefix + str(int(round(value)))
	return "%s%.1f%s" % [prefix, value, units[unit_index]]
