extends Control
## Stage 1 HUD: money label, income label, one upgrade button per stage.
## This script ONLY reads Economy/GameState and refreshes on their signals.
## The widgets are built in code (see _build_layout) so main.tscn stays tiny
## and the layout rules are easy to adjust in one place.
## Stage 2 puts the visible airport behind this HUD.

var _money_label: Label
var _income_label: Label
var _bottleneck_label: Label
var _fleet_label: Label
var _buttons: Dictionary = {} # StringName -> Button


func _ready() -> void:
	_build_layout()
	Economy.money_changed.connect(_refresh)
	Economy.upgrades_changed.connect(_refresh)
	_refresh()


func _on_upgrade_pressed(stage_id: StringName) -> void:
	Economy.try_upgrade(stage_id)
	# Success emits upgrades_changed -> _refresh(). Failure changes nothing.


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

	_fleet_label.text = "Fleet: %d plane(s)   %.1f pax/s   Fare $%.1f" % [
		Economy.total_planes(),
		Economy.fleet_capacity(),
		Economy.current_fare(),
	]


# --- Layout (built once in _ready) -------------------------------------------

func _build_layout() -> void:
	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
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

	# Empty space in the middle (the airport goes here in Stage 2).
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(spacer)

	# Bottom panel: bottleneck, upgrade buttons, fleet line.
	var bottom_panel := PanelContainer.new()
	var bottom_margin: MarginContainer = _make_margin(20, 20, 16, 16)
	bottom_panel.add_child(bottom_margin)
	var bottom_box := VBoxContainer.new()
	bottom_box.add_theme_constant_override("separation", 10)
	bottom_margin.add_child(bottom_box)

	_bottleneck_label = _make_label(26)
	_bottleneck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(_bottleneck_label)

	for i in Economy.stage_ids().size():
		var stage_id: StringName = Economy.stage_ids()[i]
		var button := Button.new()
		button.custom_minimum_size = Vector2(0.0, 92.0)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 26)
		button.pressed.connect(_on_upgrade_pressed.bind(stage_id))
		bottom_box.add_child(button)
		_buttons[stage_id] = button

	_fleet_label = _make_label(24)
	_fleet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(_fleet_label)

	var hint: Label = _make_label(20, "Upgrade the [SLOWEST] stage to raise income.")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bottom_box.add_child(hint)

	layout.add_child(bottom_panel)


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
