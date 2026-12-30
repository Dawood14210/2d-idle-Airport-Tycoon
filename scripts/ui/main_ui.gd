extends Control
## Stage 3 HUD: money/income on top, tabbed buying panel at the bottom
## (Upgrades / Fleet / Staff), tap hint, and the offline-earnings popup.
## This script ONLY reads Economy/GameState and refreshes on their signals.
## The widgets are built in code (see _build_layout) so main.tscn stays tiny
## and the layout rules are easy to adjust in one place.

var _money_label: Label
var _income_label: Label
var _bottleneck_label: Label
var _fleet_label: Label
var _buttons: Dictionary = {} # StringName -> Button (stage upgrades)
var _plane_buttons: Dictionary = {} # StringName -> Button
var _manager_buttons: Dictionary = {} # StringName -> Button
var _stand_button: Button
var _upgrades_box: VBoxContainer
var _fleet_box: VBoxContainer
var _staff_box: VBoxContainer
var _tab_buttons: Dictionary = {} # StringName -> Button
var _popup: Control
var _popup_text: Label


func _ready() -> void:
	_build_layout()
	Economy.money_changed.connect(_refresh)
	Economy.upgrades_changed.connect(_refresh)
	SaveManager.offline_earnings_ready.connect(_on_offline_earnings)
	_refresh()


func _on_upgrade_pressed(stage_id: StringName) -> void:
	Economy.try_upgrade(stage_id)
	# Success emits upgrades_changed -> _refresh(). Failure changes nothing.


func _on_plane_pressed(plane_id: StringName) -> void:
	Economy.try_buy_plane(plane_id)


func _on_stand_pressed() -> void:
	Economy.try_buy_stand()


func _on_manager_pressed(stage_id: StringName) -> void:
	Economy.try_buy_manager(stage_id)


func _on_tab_pressed(tab_id: StringName) -> void:
	_upgrades_box.visible = tab_id == &"upgrades"
	_fleet_box.visible = tab_id == &"fleet"
	_staff_box.visible = tab_id == &"staff"


func _on_offline_earnings(amount: float, seconds_away: float) -> void:
	_popup_text.text = "Welcome back!\n\nYour airport earned $%s\nwhile you were away (%s)." % [
		Economy.format_amount(amount), _format_duration(seconds_away),
	]
	_popup.visible = true


func _format_duration(seconds: float) -> String:
	if seconds < 90.0:
		return "%d seconds" % int(seconds)
	if seconds < 5400.0:
		return "%d minutes" % int(seconds / 60.0)
	return "%.1f hours" % (seconds / 3600.0)


func _refresh() -> void:
	_money_label.text = "Money  $%s" % Economy.format_amount(Economy.money)
	_income_label.text = "$%s per second" % Economy.format_amount(Economy.income_per_second())

	var bottleneck: StringName = Economy.bottleneck_stage()
	_bottleneck_label.text = "Slowest stage: %s (%.1f pax/s)" % [
		Economy.stage_display_name(bottleneck),
		Economy.capacity_of(bottleneck),
	]

	for i in Economy.stage_ids().size():
		var stage_id: StringName = Economy.stage_ids()[i]
		var button: Button = _buttons[stage_id] as Button
		var data: StageData = Economy.get_stage_data(stage_id)
		if data == null:
			# Economy already printed the reason in Output. Show that on the
			# button instead of dereferencing null and crashing the HUD.
			button.text = "%s  (data missing - see Output)" % String(stage_id)
			button.disabled = true
			continue
		var level: int = GameState.get_level(stage_id)
		var now_cap: float = Economy.capacity_at_level(stage_id, level)
		var next_cap: float = Economy.capacity_at_level(stage_id, level + 1)
		var cost: float = Economy.upgrade_cost(stage_id)
		var marker: String = "  [SLOWEST]" if stage_id == bottleneck else ""
		button.text = "%s  Lv %d%s\n%.1f -> %.1f pax/s    Cost $%s" % [
			data.display_name, level, marker, now_cap, next_cap,
			Economy.format_amount(cost),
		]
		button.disabled = not Economy.can_afford(cost)

	_fleet_label.text = "Fleet: %d plane(s)   %.1f pax/s   Fare $%.1f   Stands %d (free %d)" % [
		Economy.total_planes(),
		Economy.capacity_of(&"fleet"),
		Economy.current_fare(),
		GameState.get_stand_count(),
		GameState.free_stands(),
	]

	var stand_cost: float = Economy.next_stand_cost()
	_stand_button.text = "Buy stand  (%d owned, %d free)\nCost $%s" % [
		GameState.get_stand_count(), GameState.free_stands(),
		Economy.format_amount(stand_cost),
	]
	_stand_button.disabled = not Economy.can_afford(stand_cost)

	for i in Economy.plane_ids().size():
		var plane_id: StringName = Economy.plane_ids()[i]
		var plane_button: Button = _plane_buttons[plane_id] as Button
		var pdata: PlaneData = Economy.get_plane_data(plane_id)
		if pdata == null:
			plane_button.text = "%s  (data missing - see Output)" % String(plane_id)
			plane_button.disabled = true
			continue
		var reason: String = Economy.plane_block_reason(plane_id)
		var reason_text: String = "   [%s]" % reason if reason != "" else ""
		plane_button.text = "%s  x%d   +%.1f pax/s   Fare x%.1f\nCost $%s%s" % [
			pdata.display_name, GameState.get_plane_count(plane_id),
			pdata.passengers_per_sec, pdata.fare_multiplier,
			Economy.format_amount(pdata.price), reason_text,
		]
		plane_button.disabled = reason != "" or not Economy.can_afford(pdata.price)

	var staff_ids: Array[StringName] = [&"checkin", &"security", &"boarding", &"fleet"]
	for stage_id in staff_ids:
		var manager_button: Button = _manager_buttons[stage_id] as Button
		var hired: bool = GameState.has_manager(stage_id)
		if hired:
			manager_button.text = "%s manager hired (capacity x2)" % Economy.stage_display_name(stage_id)
			manager_button.disabled = true
		else:
			var mcost: float = Economy.manager_cost_of(stage_id)
			manager_button.text = "%s manager\nDoubles capacity    Cost $%s" % [
				Economy.stage_display_name(stage_id), Economy.format_amount(mcost),
			]
			manager_button.disabled = not Economy.can_afford(mcost)


# --- Layout (built once in _ready) -------------------------------------------

func _build_layout() -> void:
	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	# IGNORE so taps in the middle (on passengers/planes) reach the airport
	# view's _unhandled_input instead of being eaten by this full-rect box.
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout)

	# Top bar: money + income.
	var top_bar := PanelContainer.new()
	var top_margin: MarginContainer = _make_margin(20, 20, 14, 14)
	top_bar.add_child(top_margin)
	var top_box := VBoxContainer.new()
	top_box.add_theme_constant_override("separation", 2)
	top_margin.add_child(top_box)
	_money_label = _make_label(46)
	_income_label = _make_label(28)
	top_box.add_child(_money_label)
	top_box.add_child(_income_label)
	layout.add_child(top_bar)

	# Empty space in the middle (the visible airport lives here; clicks that
	# miss the buttons land here and are handled by airport_view for taps).
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(spacer)

	# Bottom panel: bottleneck, tabs, tab content, fleet line, hint.
	var bottom_panel := PanelContainer.new()
	var bottom_margin: MarginContainer = _make_margin(20, 20, 16, 16)
	bottom_panel.add_child(bottom_margin)
	var bottom_box := VBoxContainer.new()
	bottom_box.add_theme_constant_override("separation", 10)
	bottom_margin.add_child(bottom_box)

	_bottleneck_label = _make_label(26)
	_bottleneck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(_bottleneck_label)

	# Tab buttons (Upgrades / Fleet / Staff).
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	bottom_box.add_child(tab_row)
	var tab_group := ButtonGroup.new()
	_make_tab(tab_row, tab_group, &"upgrades", "Upgrades")
	_make_tab(tab_row, tab_group, &"fleet", "Fleet")
	_make_tab(tab_row, tab_group, &"staff", "Staff")

	# Upgrades tab: one button per stage.
	_upgrades_box = _make_tab_box(bottom_box)
	for i in Economy.stage_ids().size():
		var stage_id: StringName = Economy.stage_ids()[i]
		var button := Button.new()
		button.custom_minimum_size = Vector2(0.0, 92.0)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 26)
		button.pressed.connect(_on_upgrade_pressed.bind(stage_id))
		_upgrades_box.add_child(button)
		_buttons[stage_id] = button

	# Fleet tab: summary, stand button, one button per plane type.
	_fleet_box = _make_tab_box(bottom_box)
	_fleet_box.visible = false
	_fleet_label = _make_label(24)
	_fleet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fleet_box.add_child(_fleet_label)
	_stand_button = _make_buy_button(_fleet_box)
	_stand_button.pressed.connect(_on_stand_pressed)
	for i in Economy.plane_ids().size():
		var plane_id: StringName = Economy.plane_ids()[i]
		var plane_button := _make_buy_button(_fleet_box)
		plane_button.pressed.connect(_on_plane_pressed.bind(plane_id))
		_plane_buttons[plane_id] = plane_button

	# Staff tab: one manager button per stage (+ fleet).
	_staff_box = _make_tab_box(bottom_box)
	_staff_box.visible = false
	var staff_ids: Array[StringName] = [&"checkin", &"security", &"boarding", &"fleet"]
	for stage_id in staff_ids:
		var manager_button := _make_buy_button(_staff_box)
		manager_button.pressed.connect(_on_manager_pressed.bind(stage_id))
		_manager_buttons[stage_id] = manager_button

	var hint: Label = _make_label(20, "Upgrade the [SLOWEST] stage. Tap a passenger to earn a fare!")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(hint)

	_build_popup()


func _make_buy_button(parent: Container) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0.0, 80.0)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 24)
	parent.add_child(button)
	return button


func _make_tab_box(parent: Container) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	parent.add_child(box)
	return box


func _make_tab(row: HBoxContainer, group: ButtonGroup, tab_id: StringName, title: String) -> void:
	var tab := Button.new()
	tab.text = title
	tab.toggle_mode = true
	tab.button_group = group
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.custom_minimum_size = Vector2(0.0, 56.0)
	tab.add_theme_font_size_override("font_size", 24)
	tab.pressed.connect(_on_tab_pressed.bind(tab_id))
	row.add_child(tab)
	_tab_buttons[tab_id] = tab
	if tab_id == &"upgrades":
		tab.button_pressed = true


## Centered overlay shown when offline earnings were granted.
func _build_popup() -> void:
	_popup = Control.new()
	_popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup.visible = false
	add_child(_popup)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_popup.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	center.add_child(panel)
	var margin: MarginContainer = _make_margin(24, 24, 24, 24)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	margin.add_child(box)
	_popup_text = _make_label(28)
	_popup_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_popup_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_popup_text)
	var ok_button := Button.new()
	ok_button.text = "Collect"
	ok_button.custom_minimum_size = Vector2(0.0, 64.0)
	ok_button.add_theme_font_size_override("font_size", 26)
	ok_button.pressed.connect(_on_popup_ok)
	box.add_child(ok_button)


func _on_popup_ok() -> void:
	_popup.visible = false


func _make_label(font_size: int, text: String = "") -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _make_margin(left: int, right: int, top: int, bottom: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_bottom", bottom)
	return margin
