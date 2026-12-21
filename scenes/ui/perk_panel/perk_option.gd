class_name PerkOption
extends PanelContainer

## One perk card in PerkPanel and StationPerkPick. The card itself is the pick: hovering it (or pad
## focus, while a pad is in use) lights its border (hover_style) and grows it slightly; a left click,
## or the pad's A while focused, emits picked. Styles and the centred pivot live in perk_option.tscn.

signal picked

## Panel style while hovered or focused (the normal one is the scene's panel override).
@export var hover_style: StyleBox
@export var hover_scale := 1.05
@export var hover_duration := 0.1

var _normal_style: StyleBox
var _hovered := false
var _tween: Tween


func _ready() -> void:
	_normal_style = get_theme_stylebox("panel")
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	focus_entered.connect(_refresh)
	focus_exited.connect(_refresh)
	InputManager.input_mode_changed.connect(_on_input_mode_changed)


func _gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse != null and mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		picked.emit()
	elif event.is_action_pressed(&"ui_accept"):
		accept_event()
		picked.emit()


func _on_mouse_entered() -> void:
	_hovered = true
	_refresh()


func _on_mouse_exited() -> void:
	_hovered = false
	_refresh()


func _on_input_mode_changed(_using_gamepad: bool) -> void:
	_refresh()


func _refresh() -> void:
	var lit := _hovered or (has_focus() and InputManager.is_using_gamepad())
	add_theme_stylebox_override("panel", hover_style if lit and hover_style != null else _normal_style)
	if _tween != null:
		_tween.kill()
	var speed := maxf(GameClock.game_speed, 0.01)
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "offset_transform_scale", Vector2.ONE * (hover_scale if lit else 1.0), hover_duration / speed)
