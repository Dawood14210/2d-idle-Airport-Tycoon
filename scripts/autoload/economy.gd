extends Node
## Economy (autoload): ALL money math. No UI, no visuals.
## Numbers come from data/*.tres, ownership from GameState.
## income_per_sec = min(check-in, security, boarding, fleet) * fare * bonuses

signal money_changed
signal upgrades_changed

## All tuning data, preloaded (not load()ed at runtime) so the editor
## validates the files at compile time. Still tune numbers in data/*.tres.
## Deliberately UNTYPED: a typed preload (e.g. `: StageData`) fails to
## parse while the editor is doing its first scan — the global class
## cache isn't built yet, so the .tres loads script-less and the type
## check rejects it. Plain preloads parse in every state; _load_data
## checks the types at runtime instead.
const CHECKIN_DATA = preload("res://data/stages/checkin.tres")
const SECURITY_DATA = preload("res://data/stages/security.tres")
const BOARDING_DATA = preload("res://data/stages/boarding.tres")
const PROPELLER_DATA = preload("res://data/planes/propeller.tres")
const REGIONAL_DATA = preload("res://data/planes/regional.tres")
const NARROWBODY_DATA = preload("res://data/planes/narrowbody.tres")
const WIDEBODY_DATA = preload("res://data/planes/widebody.tres")
const SKARDU_DATA = preload("res://data/cities/skardu.tres")
## At these levels capacity doubles again (x2, then x4, then x8 total).
const MILESTONE_LEVELS: Array[int] = [25, 50, 100]
const FLEET_ID: StringName = &"fleet"
## Fleet manager price. The fleet has no StageData of its own, so this one
## number lives here instead of in a .tres (tune it alongside the rest).
const FLEET_MANAGER_COST: float = 10000.0

var money: float = 0.0
## Total earned. Prestige stars (Stage 5) are calculated from this,
## so we track it from day one instead of migrating the save later.
var lifetime_earnings: float = 0.0

var _stages: Dictionary = {} # StringName -> StageData
var _planes: Dictionary = {} # StringName -> PlaneData
var _stage_ids: Array[StringName] = [&"checkin", &"security", &"boarding"]
var _plane_ids: Array[StringName] = [&"propeller", &"regional", &"narrowbody", &"widebody"]
var _base_fare: float = 5.0
## Tap-a-passenger rate limit: at most 5 taps per second (fixed window).
var _tap_window_start_ms: int = 0
var _taps_this_second: int = 0


func _ready() -> void:
	_load_data()
	GameState.levels_changed.connect(_on_upgrades_changed)
	GameState.fleet_changed.connect(_on_upgrades_changed)
	GameState.stands_changed.connect(_on_upgrades_changed)
	GameState.managers_changed.connect(_on_upgrades_changed)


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
		# Should be impossible (data is preloaded), but never crash on it:
		# 0.0 capacity ($0 income) beats a Nil error.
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
		if plane == null:
			continue # script-less data can't be summed; skip it
		total += plane.passengers_per_sec * float(GameState.get_plane_count(plane_id))
	return total


## One door for all four stages, so the bottleneck check stays simple.
## A hired manager doubles its stage's capacity (Stage 3).
func capacity_of(stage_id: StringName) -> float:
	var capacity: float = fleet_capacity() if stage_id == FLEET_ID else stage_capacity(stage_id)
	if GameState.has_manager(stage_id):
		capacity *= 2.0
	return capacity


## Manager price: $1,000 / $2,500 / $5,000 per stage (in the .tres files),
## $10,000 for the fleet (FLEET_MANAGER_COST).
func manager_cost_of(stage_id: StringName) -> float:
	if stage_id == FLEET_ID:
		return FLEET_MANAGER_COST
	var data: StageData = get_stage_data(stage_id)
	if data == null:
		return 0.0
	return data.manager_cost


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
		if plane == null:
			continue # script-less data (see _load_data); skip it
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


# --- Stands, planes, managers (Stage 3) -----------------------------------------

## Next stand price: $500 for the second stand, then x3 per stand owned.
func next_stand_cost() -> float:
	var owned_stands: int = GameState.get_stand_count()
	return 500.0 * pow(3.0, float(maxi(owned_stands - 1, 0)))


func try_buy_stand() -> bool:
	var cost: float = next_stand_cost()
	if money < cost:
		return false
	money -= cost
	GameState.add_stand()
	return true


## Why can't this plane be bought right now? "" means it can (price aside).
func plane_block_reason(plane_id: StringName) -> String:
	var data: PlaneData = get_plane_data(plane_id)
	if data == null:
		return "Data missing"
	if data.needs_second_runway and not GameState.has_second_runway():
		return "Needs 2nd runway"
	if GameState.free_stands() <= 0:
		return "No free stand"
	return ""


func try_buy_plane(plane_id: StringName) -> bool:
	var data: PlaneData = get_plane_data(plane_id)
	if data == null or plane_block_reason(plane_id) != "":
		return false
	if money < data.price:
		return false
	money -= data.price
	GameState.add_plane(plane_id)
	return true


func try_buy_manager(stage_id: StringName) -> bool:
	if GameState.has_manager(stage_id):
		return false
	var cost: float = manager_cost_of(stage_id)
	if money < cost:
		return false
	money -= cost
	GameState.set_manager(stage_id)
	return true


# --- Tap a passenger --------------------------------------------------------------

## Tapping a passenger earns one fare. At most 5 taps per second.
func try_tap() -> bool:
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _tap_window_start_ms >= 1000:
		_tap_window_start_ms = now_ms
		_taps_this_second = 0
	if _taps_this_second >= 5:
		return false
	_taps_this_second += 1
	apply_earnings(current_fare())
	return true


# --- Saving / offline (used by SaveManager) ---------------------------------------

## Loads money totals from a save file.
func load_save(saved_money: float, saved_lifetime: float) -> void:
	money = saved_money
	lifetime_earnings = saved_lifetime
	money_changed.emit()


## Adds earned money (offline earnings, taps) and notifies listeners.
func apply_earnings(amount: float) -> void:
	money += amount
	lifetime_earnings += amount
	money_changed.emit()


## Offline earnings: 50% of the live income rate, for up to 2 hours away.
## Negative time (clock skew) clamps to zero.
func offline_earnings(seconds_away: float) -> float:
	var clamped: float = clampf(seconds_away, 0.0, 2.0 * 3600.0)
	return income_per_second() * clamped * 0.5


# --- Accessors for the UI ------------------------------------------------------

func get_stage_data(stage_id: StringName) -> StageData:
	# Preloaded data (_load_data) guarantees a hit for real stage ids.
	# The null guards in callers cover anything unexpected.
	return _stages.get(stage_id) as StageData


func get_plane_data(plane_id: StringName) -> PlaneData:
	return _planes.get(plane_id) as PlaneData


func stage_ids() -> Array[StringName]:
	return _stage_ids


func plane_ids() -> Array[StringName]:
	return _plane_ids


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
	# Index the preloaded tuning data by stable ids (must match the id
	# fields in data/*.tres). The _*_or_default() helpers normalize each
	# preload into a properly-typed object (see _stage_data_from for why),
	# falling back to built-in spec defaults (+ warning) if a file is
	# unreadable — the .tres stays authoritative whenever it loads.
	_stages[&"checkin"] = _stage_or_default(&"checkin", CHECKIN_DATA)
	_stages[&"security"] = _stage_or_default(&"security", SECURITY_DATA)
	_stages[&"boarding"] = _stage_or_default(&"boarding", BOARDING_DATA)
	_planes[&"propeller"] = _plane_or_default(&"propeller", PROPELLER_DATA)
	_planes[&"regional"] = _plane_or_default(&"regional", REGIONAL_DATA)
	_planes[&"narrowbody"] = _plane_or_default(&"narrowbody", NARROWBODY_DATA)
	_planes[&"widebody"] = _plane_or_default(&"widebody", WIDEBODY_DATA)
	var skardu_data: CityData = _city_data_from(SKARDU_DATA)
	if skardu_data != null:
		_base_fare = skardu_data.base_fare


## _stage_data_from, or built-in spec defaults (+ warning) if unreadable.
## Emergency net only: on a healthy setup the .tres always loads and this
## never triggers. (Seen on 4.8 when the editor's .godot caches were built
## mid-scan: delete the .godot folder and reopen to heal it for good.)
func _stage_or_default(stage_id: StringName, res: Resource) -> StageData:
	var data: StageData = _stage_data_from(res)
	if data != null:
		return data
	push_warning("Economy: stage '%s' unreadable - using built-in defaults." % String(stage_id))
	data = StageData.new()
	data.stage_id = stage_id
	data.cost_growth = 1.15
	match stage_id:
		&"security":
			data.display_name = "Security"
			data.base_rate = 0.4
			data.base_cost = 40.0
			data.manager_cost = 2500.0
		&"boarding":
			data.display_name = "Boarding"
			data.base_rate = 0.6
			data.base_cost = 60.0
			data.manager_cost = 5000.0
		_:
			data.display_name = "Check-in"
			data.base_rate = 0.5
			data.base_cost = 15.0
			data.manager_cost = 1000.0
	return data


## _plane_data_from, or built-in spec defaults (+ warning) if unreadable.
## Texture stays null in defaults (plane.gd preloads the art directly);
## Stage 3's fleet code will revisit this.
func _plane_or_default(plane_id: StringName, res: Resource) -> PlaneData:
	var data: PlaneData = _plane_data_from(res)
	if data != null:
		return data
	push_warning("Economy: plane '%s' unreadable - using built-in defaults." % String(plane_id))
	data = PlaneData.new()
	data.plane_id = plane_id
	match plane_id:
		&"regional":
			data.display_name = "Regional Jet"
			data.passengers_per_sec = 0.8
			data.fare_multiplier = 2.0
			data.price = 5000.0
		&"narrowbody":
			data.display_name = "Narrow-body"
			data.passengers_per_sec = 1.5
			data.fare_multiplier = 4.0
			data.price = 100000.0
		&"widebody":
			data.display_name = "Wide-body"
			data.passengers_per_sec = 2.0
			data.fare_multiplier = 8.0
			data.price = 2000000.0
			data.needs_second_runway = true
		_:
			data.display_name = "Propeller"
			data.passengers_per_sec = 0.5
			data.fare_multiplier = 1.0
			data.price = 250.0
	return data


## Normalizes a preloaded stage .tres into a StageData.
## QUIRK (seen on Godot 4.8 after a version switch): the preload can come
## back carrying a *different copy* of its script (loaded by path vs by
## UID), so `res as StageData` fails even though the file is fine. When
## that happens we copy the values into a fresh StageData created from
## the class itself — casts succeed from then on. If even the values
## are missing, return null and let the caller's guards take over.
func _stage_data_from(res: Resource) -> StageData:
	if res == null:
		return null
	var typed: StageData = res as StageData
	if typed != null:
		return typed
	if res.get("base_rate") == null:
		return null
	var data := StageData.new()
	data.stage_id = StringName(res.get("stage_id"))
	data.display_name = String(res.get("display_name"))
	data.base_rate = float(res.get("base_rate"))
	data.base_cost = float(res.get("base_cost"))
	data.cost_growth = float(res.get("cost_growth"))
	var manager_cost_value: Variant = res.get("manager_cost")
	if manager_cost_value != null:
		data.manager_cost = float(manager_cost_value)
	return data


## Same normalization as _stage_data_from, for planes.
func _plane_data_from(res: Resource) -> PlaneData:
	if res == null:
		return null
	var typed: PlaneData = res as PlaneData
	if typed != null:
		return typed
	if res.get("passengers_per_sec") == null:
		return null
	var data := PlaneData.new()
	data.plane_id = StringName(res.get("plane_id"))
	data.display_name = String(res.get("display_name"))
	data.passengers_per_sec = float(res.get("passengers_per_sec"))
	data.fare_multiplier = float(res.get("fare_multiplier"))
	data.price = float(res.get("price"))
	data.needs_second_runway = bool(res.get("needs_second_runway"))
	data.texture = res.get("texture") as Texture2D
	return data


## Same normalization as _stage_data_from, for the city.
func _city_data_from(res: Resource) -> CityData:
	if res == null:
		return null
	var typed: CityData = res as CityData
	if typed != null:
		return typed
	if res.get("base_fare") == null:
		return null
	var data := CityData.new()
	data.city_id = StringName(res.get("city_id"))
	data.display_name = String(res.get("display_name"))
	data.base_fare = float(res.get("base_fare"))
	return data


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
