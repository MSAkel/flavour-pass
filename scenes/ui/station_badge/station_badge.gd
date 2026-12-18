class_name StationBadge
extends Control

## Station type, level and serving progress, seated in map space right of a station row.
## Hover opens the StationMenu: Meals served, active perks and every Station type.
## The look lives in station_badge.tscn. Its frame, fill, icon box and level tab are white there
## and take tones of the Station's color here. A typed row short of its setup is dimmed and shows
## the cards it still lacks (the MissingSetupChip, like a Meal's missing recipe chip). When the setup
## is met the badge brightens past its color, then settles on it.

const BASE_COLOR := Color(0.78, 0.72, 0.66, 1)
## How far a Station whose setup is unmet fades toward BASE_COLOR, at full dim.
const PERKS_OFF_FADE := 0.6
## Modulate on the badge's frame, fill, content and level tab at full dim and at the flash peak.
const DIM_MODULATE := Color(0.5, 0.5, 0.5, 1)
const FLASH_MODULATE := Color(1.35, 1.35, 1.35, 1)
## Tone: -1 dim (setup unmet), 0 the Station's color, 1 the flash peak.
const TONE_DIM := -1.0
const TONE_BASE := 0.0
const TONE_FLASH := 1.0
const FLASH_RISE_TIME := 0.16
const FLASH_SETTLE_TIME := 0.35
const DIM_TIME := 0.25
## How far each part is darkened from the Station's color, and how far the text is lightened.
const FILL_DARKEN := 0.8
const ICON_BOX_DARKEN := 0.65
const LEVEL_FILL_DARKEN := 0.5
const TEXT_LIGHTEN := 0.3
const PUNCH_SCALE := 1.16
const LEVEL_PUNCH_SCALE := 1.4
const LEVEL_FLASH_SCENE := preload("res://scenes/ui/station_badge/station_level_flash.tscn")

var segment_index := -1
var _level_flash: StationLevelFlash
var _map: Board
var _progress_tween: Tween
## Last drawn setup state, so the badge flashes only when the setup becomes met. Null before the
## first draw and on a row with no type.
var _shown_setup_met: Variant = null
## Tone drawn now (see TONE_DIM), the one the tween heads for, and that tween.
var _tone := TONE_BASE
var _tone_target := TONE_BASE
var _tone_tween: Tween

@onready var _frame: NinePatchRect = %Frame
@onready var _content: Control = %Content
@onready var _fill: ColorRect = %Fill
@onready var _icon_box: ColorRect = %IconBox
@onready var _icon: TextureRect = %Icon
@onready var _name_label: Label = %NameLabel
@onready var _level_tab: Control = %LevelTab
@onready var _level_border: NinePatchRect = %Border
@onready var _level_fill: ColorRect = %LevelFill
@onready var _level_label: Label = %LevelLabel
@onready var _progress_row: Control = %ProgressRow
@onready var _progress: ProgressBar = %Progress
@onready var _progress_label: Label = %ProgressLabel
@onready var _chip: NextStationChip = %NextStationChip
@onready var _phase_row: HBoxContainer = %PhaseRow
@onready var _prev_type_button: Button = %PrevTypeButton
@onready var _next_type_button: Button = %NextTypeButton
@onready var _type_hint: Label = %TypeHint
@onready var _level_up_button: Button = %LevelUpButton
@onready var _missing_chip: Control = %MissingSetupChip
@onready var _missing_row: HBoxContainer = %MissingSetupRow


## Call after the badge is in the tree.
func setup(map: Board, index: int) -> void:
	_map = map
	segment_index = index
	_chip.setup(map, index)
	mouse_entered.connect(show_tooltip)
	mouse_exited.connect(hide_tooltip)
	EventBus.station_state_changed.connect(_on_station_state_changed)
	EventBus.station_type_changed.connect(_on_station_type_changed)
	EventBus.station_leveled_up.connect(_on_station_leveled_up)
	EventBus.station_setups_evaluated.connect(_refresh_missing_setup)
	_prev_type_button.pressed.connect(_cycle_type.bind(-1))
	_next_type_button.pressed.connect(_cycle_type.bind(1))
	_level_up_button.pressed.connect(_on_level_up_pressed)
	refresh(false)


## Prep: arrows set this row's type (Fresh Board Each Day). Night: +1 Level spends a free level on
## this row's type, once a Night per Station (NightManager.can_take_free_level). Hidden otherwise.
func _process(_delta: float) -> void:
	if segment_index < 0 or PlaytestContext.skip_presentation:
		return
	var prep := RoundFlow.is_in_prep()
	var night := RoundFlow.is_in_night() and NightManager.can_take_free_level(segment_index)
	_phase_row.visible = prep or night
	_prev_type_button.visible = prep
	_next_type_button.visible = prep
	_type_hint.visible = prep
	_level_up_button.visible = night


## Prep: a right click on the badge resets the row to the base Station (no type). Meals no longer at
## home go back to the prep hand (StationManager.set_station_type).
func _gui_input(event: InputEvent) -> void:
	if segment_index < 0 or not RoundFlow.is_in_prep() or RoundFlow.is_choosing_meal():
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		return
	accept_event()
	if StationManager.get_station_type(segment_index) == null:
		return
	if StationManager.set_station_type(segment_index, ""):
		AudioManager.play_sfx(UISounds.CLICK)


func _cycle_type(step: int) -> void:
	if StationManager.cycle_station_type(segment_index, step):
		AudioManager.play_sfx(UISounds.CLICK)


func _on_level_up_pressed() -> void:
	if NightManager.assign_free_level(segment_index):
		AudioManager.play_sfx(UISounds.CLICK)


## Redraws from StationManager. animate_progress tweens the serving bar instead of snapping.
func refresh(animate_progress: bool = true) -> void:
	var station_type := StationManager.get_station_type(segment_index)
	_icon.texture = station_type.icon if station_type != null else null
	_icon.visible = station_type != null
	_name_label.text = StationManager.get_station_name(segment_index)
	_level_label.text = "Lv%d" % StationManager.get_level(segment_index)
	_refresh_setup_tone(station_type != null, animate_progress)
	_refresh_missing_setup()

	# Base stations do not progress, so they show no serving bar.
	_progress_row.visible = station_type != null
	var served := StationManager.get_served(segment_index)
	var next := StationManager.get_next_threshold(segment_index)
	var floor_count := StationManager.get_current_threshold(segment_index)
	if next < 0:
		_progress_label.text = "MAX"
		_set_progress(1.0, animate_progress)
	else:
		_progress_label.text = "%d/%d" % [served, next]
		var span := maxi(next - floor_count, 1)
		_set_progress(float(served - floor_count) / float(span), animate_progress)


## Dimmed while the row's type lacks its setup, the Station's color while met. Becoming met flashes
## brighter, then settles: dim -> bright -> base. A row with no type keeps the base look.
func _refresh_setup_tone(typed: bool, animate: bool) -> void:
	var met := typed and StationManager.is_setup_met(segment_index)
	var became_met := met and _shown_setup_met != null and not bool(_shown_setup_met)
	_shown_setup_met = met if typed else null
	var target := TONE_BASE if met or not typed else TONE_DIM
	var can_animate := animate and not PlaytestContext.skip_presentation and is_inside_tree()
	if became_met and can_animate:
		_tween_tone([TONE_FLASH, TONE_BASE], [FLASH_RISE_TIME, FLASH_SETTLE_TIME])
		return
	# A redraw for something else (a serve, a level) leaves a running flash or fade alone.
	if target == _tone_target and _tone_tween != null and _tone_tween.is_valid():
		_apply_tone(_tone)
		return
	if can_animate and target != _tone:
		_tween_tone([target], [DIM_TIME])
		return
	_kill_tone_tween()
	_tone_target = target
	_apply_tone(target)


func _tween_tone(steps: Array[float], times: Array[float]) -> void:
	_kill_tone_tween()
	_tone_target = steps[-1]
	_tone_tween = create_tween()
	var from := _tone
	for i in steps.size():
		_tone_tween.tween_method(_apply_tone, from, steps[i], times[i] / _speed()).set_trans(
			Tween.TRANS_SINE
		).set_ease(Tween.EASE_OUT)
		from = steps[i]


func _kill_tone_tween() -> void:
	if _tone_tween != null and _tone_tween.is_valid():
		_tone_tween.kill()
	_tone_tween = null


## Draws the badge at tone (see TONE_DIM): below 0 fades the color toward BASE_COLOR and darkens,
## above 0 brightens past the color.
func _apply_tone(tone: float) -> void:
	_tone = tone
	var color := _type_color()
	var shade := Color.WHITE
	if tone < 0.0:
		color = color.lerp(BASE_COLOR, PERKS_OFF_FADE * -tone)
		shade = Color.WHITE.lerp(DIM_MODULATE, -tone)
	elif tone > 0.0:
		shade = Color.WHITE.lerp(FLASH_MODULATE, tone)
	_apply_colors(color)
	for part: CanvasItem in [_frame, _fill, _content, _level_tab]:
		part.modulate = shade


## The icons of the cards a typed row's setup still lacks, along the badge's top edge. Hidden on a
## met setup and on a row with no type. Missing cards past the last slot are not shown.
func _refresh_missing_setup() -> void:
	var icons: Array[Texture2D] = []
	var station_type := StationManager.get_station_type(segment_index)
	if station_type != null and _map != null:
		icons = station_type.get_missing_icons(_map.get_regular_tile_cards(segment_index))
	_missing_chip.visible = not icons.is_empty()
	var slots := _missing_row.get_children()
	for i in slots.size():
		var slot := slots[i] as TextureRect
		if slot == null:
			continue
		slot.visible = i < icons.size()
		slot.texture = icons[i] if i < icons.size() else null


func _apply_colors(color: Color) -> void:
	_frame.self_modulate = color
	_level_border.self_modulate = color
	_fill.color = color.darkened(FILL_DARKEN)
	_icon_box.color = color.darkened(ICON_BOX_DARKEN)
	_level_fill.color = color.darkened(LEVEL_FILL_DARKEN)
	var text_color := color.lightened(TEXT_LIGHTEN)
	_name_label.add_theme_color_override("font_color", text_color)
	_level_label.add_theme_color_override("font_color", text_color)


func _set_progress(ratio: float, animate: bool) -> void:
	if _progress_tween != null and _progress_tween.is_valid():
		_progress_tween.kill()
	if not animate or PlaytestContext.skip_presentation or not is_inside_tree():
		_progress.value = ratio
		return
	_progress_tween = create_tween()
	_progress_tween.tween_property(_progress, "value", ratio, 0.35 / _speed()).set_trans(
		Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_OUT)


func _on_station_state_changed(index: int) -> void:
	if index == segment_index:
		refresh()


## Types change in Prep (the arrows): the badge redraws at once, with no flip or floating text.
func _on_station_type_changed(index: int, type_id: String) -> void:
	if index != segment_index:
		return
	refresh(false)
	if not type_id.is_empty() and not PlaytestContext.skip_presentation:
		AudioManager.play_sfx(UISounds.STATION_TYPE_GAINED)


func _on_station_leveled_up(index: int, level: int) -> void:
	if index != segment_index or PlaytestContext.skip_presentation:
		return
	AudioManager.play_sfx(UISounds.STATION_LEVEL_UP)
	_append_punch(create_tween(), self, PUNCH_SCALE)
	_append_punch(create_tween(), _level_tab, LEVEL_PUNCH_SCALE)
	_float_text("Level %d" % level, _station_color())
	_play_level_flash()
	if level == StationManager.MEAL_SLOT_UNLOCK_LEVEL and StationManager.has_meal_slot_lock(index):
		AudioManager.play_sfx(UISounds.MEAL_SLOT_UNLOCKED)


## Golden flash around the badge. It sits on the map, since this container would resize a child.
func _play_level_flash() -> void:
	if _map == null:
		return
	# Several levels at once restart one flash instead of stacking them.
	if is_instance_valid(_level_flash):
		_level_flash.queue_free()
	_level_flash = LEVEL_FLASH_SCENE.instantiate()
	_map.add_child(_level_flash)
	_level_flash.position = position
	_level_flash.size = size
	_level_flash.play(_speed())


## Pop target up to peak scale and settle back, after whatever tween already holds.
func _append_punch(tween: Tween, target: Control, peak: float) -> void:
	target.pivot_offset = target.size * 0.5
	tween.tween_property(target, "scale", Vector2.ONE * peak, 0.14 / _speed()).set_trans(
		Tween.TRANS_BACK
	).set_ease(Tween.EASE_OUT)
	tween.tween_property(target, "scale", Vector2.ONE, 0.2 / _speed()).set_trans(Tween.TRANS_SINE)


## The type's colour, or the base colour on a row with no type.
func _type_color() -> Color:
	var station_type := StationManager.get_station_type(segment_index)
	return station_type.color if station_type != null else BASE_COLOR


## The colour the badge settles on: the type's, faded toward the base colour while its setup is
## unmet (perks off).
func _station_color() -> Color:
	var color := _type_color()
	if StationManager.get_station_type(segment_index) != null and not StationManager.are_perks_on(segment_index):
		return color.lerp(BASE_COLOR, PERKS_OFF_FADE)
	return color


func _speed() -> float:
	return maxf(GameClock.game_speed, 0.01)


func _float_text(text: String, color: Color) -> void:
	if _map == null:
		return
	var center := get_global_transform() * (size * 0.5)
	_map.create_floating_text(center + Vector2(0, -size.y), text, color)


#region --- Tooltip ---

## Opens the StationMenu beside the badge.
func show_tooltip() -> void:
	var screen_rect := get_global_transform_with_canvas() * Rect2(Vector2.ZERO, size)
	var cards: Array[TileCard] = []
	if _map != null:
		cards = _map.get_regular_tile_cards(segment_index)
	# Clears any text tooltip first. The menu closes on that same signal.
	hide_tooltip()
	EventBus.show_station_menu.emit(segment_index, cards, screen_rect)


func hide_tooltip() -> void:
	EventBus.toggle_tooltip.emit(false, "", Rect2())

#endregion --- Tooltip ---
