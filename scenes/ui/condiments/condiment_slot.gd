class_name CondimentSlot
extends Control

## Square belt cell. Shows a grey placeholder when empty, or the condiment icon.
## The look lives in condiment_slot.tscn: size, box art, placeholder, the idle and selected wells and
## the count (shown on the Bin It slot, CondimentManager.BIN_IT_SLOT).

signal drag_started(slot_index: int)
## Pressed and released before a drag began. CondimentBelt opens the Sell button.
signal clicked(slot_index: int)

const HOLD_SELECT_SEC := 0.18
const DRAG_START_THRESHOLD_PX := 8.0
## Hover text of an empty slot, numbered from 1.
const EMPTY_TOOLTIP := "Condiment slot %d"
const BIN_IT_EMPTY_TOOLTIP := "Bin It
None left. The Merchant always sells them."
const CONTROLLER_FOCUS_SCALE := Vector2(1.04, 1.04)
# Bought at the merchant: fly in from the shelf bottle, then slam into the well. The same beats as a
# bought Technique (TechniqueSlot.play_arrival). Untuned.
const ARRIVAL_FLIGHT_DURATION := 0.38
const ARRIVAL_START_SCALE := Vector2(1.5, 1.5)
const SEAT_SQUASH_SCALE := Vector2(1.1, 0.8)
const SEAT_SQUASH_DURATION := 0.08
const SEAT_SETTLE_DURATION := 0.14
const SEAT_SHAKE_STRENGTH := 5.0
const SEAT_SHAKE_DURATION := 0.16
const SEAT_FLASH_DURATION := 0.32
const SEAT_FLASH_COLOR := Color(1.5, 1.35, 1.0, 1.0)

@export var slot_index: int = 0
@export var well_idle_style: StyleBox
@export var well_selected_style: StyleBox

@onready var _well: PanelContainer = %Well
@onready var _empty_icon: TextureRect = %EmptyIcon
@onready var _icon: TextureRect = %Icon
@onready var _count: Label = %Count
@onready var _fly_icon: TextureRect = %FlyIcon
@onready var _arrival_dust: CPUParticles2D = %ArrivalDust

var condiment: Condiment = null
var targeting := false
var controller_focused := false

var _lifted := false
## False while a panel other than the merchant is open over the belt.
var _interactive := true
var _hold_token := 0
var _press_held := false
var _press_screen_pos := Vector2.ZERO
## True while a bought condiment is still flying in: the well shows empty until it lands.
var _arriving := false
var _arrival_tween: Tween = null
## FlyIcon's resting spot over the well, as authored in the scene.
var _fly_rest := Vector2.ZERO


func _ready() -> void:
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	gui_input.connect(_on_gui_input)
	_fly_rest = _fly_icon.position
	_refresh()


func set_condiment(new_condiment: Condiment) -> void:
	condiment = new_condiment
	_refresh()


## True for the Bin It slot below the belt.
func is_bin_it_slot() -> bool:
	return slot_index == CondimentManager.BIN_IT_SLOT


func set_targeting(active: bool) -> void:
	targeting = active
	_refresh()


## Hide the slot icon while this condiment is being dragged.
func set_lifted(lifted: bool) -> void:
	_lifted = lifted
	_refresh()
	if lifted:
		EventBus.toggle_tooltip.emit(false, "", Rect2())


func set_interactive(enabled: bool) -> void:
	_interactive = enabled
	if not enabled:
		clear_press()
	_refresh()


## Where the last left press landed, in screen space.
func get_press_position() -> Vector2:
	return _press_screen_pos


func clear_press() -> void:
	_press_held = false
	_cancel_hold_drag()


func set_controller_focused(focused: bool) -> void:
	if controller_focused == focused:
		return
	controller_focused = focused
	_refresh()


func play_consume_animation() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_property(_icon, "scale", Vector2(0.2, 0.2), 0.22)
	tween.parallel().tween_property(_icon, "modulate:a", 0.0, 0.22)
	await tween.finished
	_icon.scale = Vector2.ONE
	_icon.modulate.a = 1.0


## Bought from the merchant. The bottle flies from the shelf, then slams into the well.
func play_arrival(from_global_center: Vector2) -> void:
	if PlaytestContext.skip_presentation or condiment == null:
		return
	if _arrival_tween != null and _arrival_tween.is_valid():
		_arrival_tween.kill()
	_arriving = true
	_refresh()
	var rest := _fly_rest
	var start := rest + from_global_center - (global_position + rest + _fly_icon.size * 0.5)
	_fly_icon.texture = condiment.icon
	_fly_icon.position = start
	_fly_icon.scale = ARRIVAL_START_SCALE
	_fly_icon.modulate = Color(1, 1, 1, 0)
	_fly_icon.show()
	_arrival_tween = create_tween()
	_arrival_tween.tween_method(
		func(t: float) -> void:
			# Straight line from the shelf into the well.
			_fly_icon.position = start.lerp(rest, t)
			_fly_icon.scale = ARRIVAL_START_SCALE.lerp(Vector2.ONE, t),
		0.0, 1.0, ARRIVAL_FLIGHT_DURATION
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_arrival_tween.parallel().tween_property(
		_fly_icon, "modulate:a", 1.0, ARRIVAL_FLIGHT_DURATION * 0.4
	)
	_arrival_tween.tween_callback(func() -> void:
		_fly_icon.position = rest
		_arrival_dust.restart()
		_shake_screen()
		_flash_well()
		AudioManager.play_sfx(UISounds.GROUND_IMPACT)
	)
	_arrival_tween.tween_property(_fly_icon, "scale", SEAT_SQUASH_SCALE, SEAT_SQUASH_DURATION).set_trans(
		Tween.TRANS_QUAD
	).set_ease(Tween.EASE_OUT)
	_arrival_tween.tween_property(_fly_icon, "scale", Vector2.ONE, SEAT_SETTLE_DURATION).set_trans(
		Tween.TRANS_BACK
	).set_ease(Tween.EASE_OUT)
	_arrival_tween.tween_callback(_finish_arrival.bind(rest))


func _finish_arrival(rest: Vector2) -> void:
	_arrival_tween = null
	_arriving = false
	_fly_icon.hide()
	_fly_icon.position = rest
	_fly_icon.scale = Vector2.ONE
	_fly_icon.modulate = Color.WHITE
	_refresh()


func _flash_well() -> void:
	_well.modulate = SEAT_FLASH_COLOR
	create_tween().tween_property(_well, "modulate", Color.WHITE, SEAT_FLASH_DURATION).set_trans(
		Tween.TRANS_QUAD
	).set_ease(Tween.EASE_IN)


func _shake_screen() -> void:
	var camera := get_viewport().get_camera_2d() as ShakeCamera
	if camera != null:
		camera.shake(SEAT_SHAKE_STRENGTH, SEAT_SHAKE_DURATION)


func _refresh() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if _interactive else Control.MOUSE_FILTER_IGNORE
	var highlighted := targeting or controller_focused
	_well.add_theme_stylebox_override("panel", well_selected_style if highlighted else well_idle_style)
	var filled := condiment != null
	_empty_icon.visible = not filled or _arriving
	_icon.visible = filled and not _lifted and not _arriving
	_count.visible = is_bin_it_slot() and filled
	_count.text = "x%d" % CondimentManager.bin_it_count
	scale = CONTROLLER_FOCUS_SCALE if controller_focused else Vector2.ONE
	if not filled:
		return
	_icon.texture = condiment.icon
	# Keep the authored flask colors. Do not tint with liquid_color.
	_icon.self_modulate = Color.WHITE


func _on_gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if condiment != null:
				_press_held = true
				_press_screen_pos = get_global_mouse_position()
				_begin_hold_drag()
			get_viewport().set_input_as_handled()
		else:
			var was_click := _press_held
			_press_held = false
			_cancel_hold_drag()
			if was_click:
				clicked.emit(slot_index)


func _input(event: InputEvent) -> void:
	if not _press_held or _lifted or condiment == null:
		return
	if event is InputEventMouseMotion:
		if get_global_mouse_position().distance_to(_press_screen_pos) < DRAG_START_THRESHOLD_PX:
			return
		_press_held = false
		_cancel_hold_drag()
		drag_started.emit(slot_index)
		get_viewport().set_input_as_handled()


func _begin_hold_drag() -> void:
	_hold_token += 1
	var token := _hold_token
	await get_tree().create_timer(HOLD_SELECT_SEC).timeout
	if token != _hold_token:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	if _lifted or condiment == null:
		return
	# A held press is a drag now, so its release is not a click.
	_press_held = false
	drag_started.emit(slot_index)


func _cancel_hold_drag() -> void:
	_hold_token += 1


func _on_mouse_entered() -> void:
	if _lifted:
		return
	if condiment == null:
		EventBus.toggle_tooltip.emit(true, get_empty_tooltip_text(), get_global_rect())
		return
	AudioManager.play_condiment_hover()
	EventBus.toggle_tooltip.emit(
		true,
		get_slot_tooltip_text(),
		get_global_rect()
	)


## The condiment's tooltip; Bin It adds how many are held.
func get_slot_tooltip_text() -> String:
	if condiment == null:
		return get_empty_tooltip_text()
	if is_bin_it_slot():
		return "%s (%d left)" % [condiment.get_tooltip_text(), CondimentManager.bin_it_count]
	return condiment.get_tooltip_text()


func get_empty_tooltip_text() -> String:
	if is_bin_it_slot():
		return BIN_IT_EMPTY_TOOLTIP
	return EMPTY_TOOLTIP % (slot_index + 1)


func _on_mouse_exited() -> void:
	EventBus.toggle_tooltip.emit(false, "", Rect2())
