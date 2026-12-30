extends Node
## SaveManager (autoload): JSON saving to user://save.json.
## Saves every 15 seconds, on close, and when Android pauses the app.
## On load it restores progress and grants offline earnings (50% of the
## live rate, max 2 hours), emitting offline_earnings_ready for the UI's
## "Welcome back" popup. All money math itself lives in Economy.

signal offline_earnings_ready(amount: float, seconds_away: float)

const SAVE_PATH: String = "user://save.json"
const SAVE_VERSION: int = 1
const SAVE_INTERVAL: float = 15.0
## Below this many dollars, skip the popup (a quick restart isn't a trip).
const MIN_POPUP_EARNINGS: float = 1.0

var _timer: Timer


func _ready() -> void:
	_load_game()
	_timer = Timer.new()
	_timer.wait_time = SAVE_INTERVAL
	_timer.autostart = true
	_timer.timeout.connect(save_game)
	add_child(_timer)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		save_game() # Android: app went to background
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game() # PC: window closing
		get_tree().quit()


## Writes the whole game state to user://save.json.
func save_game() -> void:
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"saved_at": int(Time.get_unix_time_from_system()),
		"money": Economy.money,
		"lifetime_earnings": Economy.lifetime_earnings,
		"levels": _string_keys(GameState.levels),
		"planes": _string_keys(GameState.owned_planes),
		"stands": GameState.get_stand_count(),
		"managers": _string_keys(GameState.managers),
		"second_runway": GameState.has_second_runway(),
		"city": "skardu",
	}
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager: could not open save file for writing.")
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


func _load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return # brand-new player: GameState/Economy defaults already set
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("SaveManager: could not open save file for reading.")
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text) as Dictionary
	if parsed == null:
		push_warning("SaveManager: save file is corrupted; starting fresh.")
		return
	Economy.load_save(float(parsed.get("money", 0.0)), float(parsed.get("lifetime_earnings", 0.0)))
	GameState.apply_save(
		_dict_or_empty(parsed.get("levels")),
		_dict_or_empty(parsed.get("planes")),
		int(parsed.get("stands", 1)),
		_dict_or_empty(parsed.get("managers")),
		bool(parsed.get("second_runway", false))
	)
	var away_seconds: float = Time.get_unix_time_from_system() - float(parsed.get("saved_at", 0))
	var earned: float = Economy.offline_earnings(away_seconds)
	if earned >= MIN_POPUP_EARNINGS:
		Economy.apply_earnings(earned)
		# Deferred: the HUD connects to this signal in its _ready, which
		# runs after the autoloads. Emitting now would miss it.
		call_deferred("_emit_offline_earnings", earned, away_seconds)


func _emit_offline_earnings(amount: float, seconds_away: float) -> void:
	offline_earnings_ready.emit(amount, seconds_away)


## JSON object keys are strings; GameState uses StringNames.
func _string_keys(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key in source.keys():
		result[String(key)] = source[key]
	return result


func _dict_or_empty(value: Variant) -> Dictionary:
	var dict: Dictionary = value as Dictionary
	return dict if dict != null else {}
