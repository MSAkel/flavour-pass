class_name StationBadge
extends Control

## Station type and level, seated in map space right of a station row.
## Hover opens the StationMenu (setup, perks, bonuses), or a "No station" tooltip on a row with no
## type. In Prep the badge's fill lightens under the mouse and a click opens the StationPicker.
## The look lives in station_badge.tscn. Its frame, fill, icon box, level tab and text are greys there
## and take the Station's color from station_badge_wipe.gdshader. A type change plays type_change
## (TypeChangePlayer, preview it in the scene): the new color wipes in left to right, the name types
## in and the icons pop. A typed row short of its setup is dimmed and shows
## the cards it still lacks (the MissingSetupChip, like a Meal's missing recipe chip). When the setup
## is met the badge brightens past its color, then settles on it.

const BASE_COLOR := Color(0.78, 0.72, 0.66, 1)
## How far a Station whose setup is unmet fades toward BASE_COLOR, at full dim.
const PERKS_OFF_FADE := 0.6
## Brightness of the badge at full dim and at the flash peak.
const DIM_SHADE := 0.5
const FLASH_SHADE := 1.35
## Tone: -1 dim (setup unmet), 0 the Station's color, 1 the flash peak.
const TONE_DIM := -1.0
const TONE_BASE := 0.0
const TONE_FLASH := 1.0
const FLASH_RISE_TIME := 0.16
const FLASH_SETTLE_TIME := 0.35
const DIM_TIME := 0.25
## Tooltip of a row with no type. Player-facing (the user's wording).
const NO_STATION_TEXT := "No station"
const LEVEL_FLASH_SCENE := preload("res://scenes/ui/station_badge/station_level_flash.tscn")

## The Fill's grey under the mouse in Prep, a little lighter than its own.
@export var hover_fill := Color(0.27, 0.27, 0.27, 1)

var segment_index := -1
var _level_flash: StationLevelFlash
var _map: Board
## Last drawn setup state, so the badge flashes only when the setup becomes met. Null before the
## first draw and on a row with no type.
var _shown_setup_met: Variant = null
## Tone drawn now (see TONE_DIM), the one the tween heads for, and that tween.
var _tone := TONE_BASE
var _tone_target := TONE_BASE
var _tone_tween: Tween
## The type color last drawn, so a type change can wipe from it.
var _shown_type_color := BASE_COLOR
var _hovered := false

@onready var _fill: ColorRect = %Fill
## The Fill's grey at rest, as authored in the scene.
@onready var _rest_fill: Color = _fill.color
@onready var _icon: TextureRect = %Icon
@onready var _name_label: Label = %NameLabel
@onready var _level_label: Label = %LevelLabel
@onready var _chip: NextStationChip = %NextStationChip
@onready var _phase_row: HBoxContainer = %PhaseRow
@onready var _level_up_button: Button = %LevelUpButton
@onready var _missing_chip: Control = %MissingSetupChip
@onready var _missing_row: HBoxContainer = %MissingSetupRow
@onready var _type_change: AnimationPlayer = %TypeChangePlayer


## Call after the badge is in the tree.
func setup(map: Board, index: int) -> void:
	_map = map
	segment_index = index
	_chip.setup(map, index)
	mouse_entered.connect(_on_hover_changed.bind(true))
	mouse_exited.connect(_on_hover_changed.bind(false))
	EventBus.station_state_changed.connect(_on_station_state_changed)
	EventBus.station_type_changed.connect(_on_station_type_changed)
	EventBus.station_leveled_up.connect(_on_station_leveled_up)
	EventBus.station_setups_evaluated.connect(_refresh_missing_setup)
	_level_up_button.pressed.connect(_on_level_up_pressed)
	refresh(false)


## Prep: the fill lightens under the mouse, since a click opens the StationPicker. Night: +1 Level
## spends a free level on this row's type, once a Night per Station (NightManager.can_take_free_level).
func _process(_delta: float) -> void:
	if segment_index < 0 or PlaytestContext.skip_presentation:
		return
	_fill.color = hover_fill if _hovered and _can_set_type() else _rest_fill
	_phase_row.visible = RoundFlow.is_in_night() and NightManager.can_take_free_level(segment_index)


## Types are set in Prep, once the Meal offer has closed.
func _can_set_type() -> bool:
	return segment_index >= 0 and RoundFlow.is_in_prep() and not RoundFlow.is_choosing_meal()


## Prep: a left click opens the StationPicker. A right click resets the row to the base Station (no
## type), which takes any Meal, so its Meals stay (StationManager.set_station_type).
func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or not _can_set_type():
		return
	if click.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		request_picker()
		return
	if click.button_index != MOUSE_BUTTON_RIGHT:
		return
	accept_event()
	if StationManager.get_station_type(segment_index) == null:
		return
	if StationManager.set_station_type(segment_index, ""):
		AudioManager.play_sfx(UISounds.CLICK)


## Opens the StationPicker for this row, or closes it when it is already open here. Not while a card
## or condiment is being aimed at the board.
func request_picker() -> void:
	if not _can_set_type() or CondimentManager.is_targeting():
		return
	var handler := _map.card_placement_handler if _map != null else null
	if handler != null and (handler.is_card_selected or handler.is_board_dragging()):
		return
	hide_tooltip()
	AudioManager.play_sfx(UISounds.CLICK)
	EventBus.station_picker_requested.emit(segment_index, _regular_cards(), _screen_rect())


func _on_level_up_pressed() -> void:
	if NightManager.assign_free_level(segment_index):
		AudioManager.play_sfx(UISounds.CLICK)


## Redraws from StationManager. animate plays the setup tone's flash instead of snapping. Waits while
## the row's type is changing: _on_station_type_changed draws the new type.
func refresh(animate: bool = true) -> void:
	if StationManager.is_changing_type(segment_index):
		return
	var station_type := StationManager.get_station_type(segment_index)
	_icon.texture = station_type.icon if station_type != null else null
	_icon.visible = station_type != null
	_name_label.text = StationManager.get_station_name(segment_index)
	_level_label.text = "Lv%d" % StationManager.get_level(segment_index)
	_refresh_setup_tone(station_type != null, animate)
	_refresh_missing_setup()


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
	# A redraw for something else (a level, a type) leaves a running flash or fade alone.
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


## Draws the badge at tone (see TONE_DIM).
func _apply_tone(tone: float) -> void:
	_tone = tone
	_shown_type_color = _type_color()
	var shade := _tone_shade(tone)
	_set_wipe(&"new_color", _tone_color(_shown_type_color, tone))
	_set_wipe(&"new_shade", shade)
	_icon.self_modulate = Color(shade, shade, shade)


## Below 0 the color fades toward BASE_COLOR.
func _tone_color(color: Color, tone: float) -> Color:
	return color.lerp(BASE_COLOR, PERKS_OFF_FADE * maxf(-tone, 0.0))


## Below 0 the badge darkens, above 0 it brightens past its color.
func _tone_shade(tone: float) -> float:
	return lerpf(1.0, DIM_SHADE, -tone) if tone < 0.0 else lerpf(1.0, FLASH_SHADE, tone)


## Sets a uniform of the badge's two wipe materials (station_badge_wipe.gdshader): the colored parts
## share one, the labels the other, which lightens.
func _set_wipe(uniform_name: StringName, value: Variant) -> void:
	for part: CanvasItem in [_fill, _name_label]:
		(part.material as ShaderMaterial).set_shader_parameter(uniform_name, value)


## The icons of the cards a typed row's setup still lacks, along the badge's top edge. Hidden on a
## met setup and on a row with no type. Missing cards past the last slot are not shown.
func _refresh_missing_setup() -> void:
	if StationManager.is_changing_type(segment_index):
		return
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


func _on_station_state_changed(index: int) -> void:
	if index == segment_index:
		refresh()


## Types change in Prep (the StationPicker): the new look wipes over the old one (_play_type_change).
func _on_station_type_changed(index: int, type_id: String) -> void:
	if index != segment_index:
		return
	# Where the old look settles, not a flash or fade still on its way there.
	_kill_tone_tween()
	var old_color := _tone_color(_shown_type_color, _tone_target)
	var old_shade := _tone_shade(_tone_target)
	refresh(false)
	if PlaytestContext.skip_presentation:
		return
	_play_type_change(old_color, old_shade)
	if not type_id.is_empty():
		AudioManager.play_sfx(UISounds.STATION_TYPE_GAINED)


## Plays type_change from the old look to the one just drawn. A change during a running one starts over
## from the look that one was heading for.
func _play_type_change(old_color: Color, old_shade: float) -> void:
	var canvas_rect := get_global_transform() * Rect2(Vector2.ZERO, size)
	_set_wipe(&"badge_left", canvas_rect.position.x)
	_set_wipe(&"badge_width", canvas_rect.size.x)
	_set_wipe(&"old_color", old_color)
	_set_wipe(&"old_shade", old_shade)
	_type_change.speed_scale = _speed()
	_type_change.stop()
	_type_change.play(&"type_change")
	_type_change.advance(0.0)


func _on_station_leveled_up(index: int, level: int) -> void:
	if index != segment_index or PlaytestContext.skip_presentation:
		return
	AudioManager.play_sfx(UISounds.STATION_LEVEL_UP)
	# The badge pops and its level tab pops harder (UiPunch children, ui_punch.tscn).
	($Punch as UiPunch).punch()
	($LevelTab/Punch as UiPunch).punch(true)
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

func _on_hover_changed(hovered: bool) -> void:
	_hovered = hovered
	if hovered:
		show_tooltip()
	else:
		hide_tooltip()


## Opens the StationMenu beside the badge, or a text tooltip on a row with no type. Nothing while the
## StationPicker is open.
func show_tooltip() -> void:
	if StationPicker.find_open(get_tree()) != null:
		return
	# Clears any text tooltip first. The menu closes on that same signal.
	hide_tooltip()
	if StationManager.get_station_type(segment_index) == null:
		EventBus.show_tooltip_beside.emit(NO_STATION_TEXT, _screen_rect())
		return
	EventBus.show_station_menu.emit(segment_index, _regular_cards(), _screen_rect())


func _screen_rect() -> Rect2:
	return get_global_transform_with_canvas() * Rect2(Vector2.ZERO, size)


func _regular_cards() -> Array[TileCard]:
	var cards: Array[TileCard] = []
	if _map != null:
		cards = _map.get_regular_tile_cards(segment_index)
	return cards


func hide_tooltip() -> void:
	EventBus.toggle_tooltip.emit(false, "", Rect2())

#endregion --- Tooltip ---
