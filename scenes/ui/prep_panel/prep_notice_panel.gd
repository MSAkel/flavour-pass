class_name PrepNoticePanel
extends Control

## Modal notice in Prep: Start Service was pressed with no Station type set
## (EventBus.prep_needs_station_type, from Hand.end_hour). OK closes it. The look lives in
## prep_notice_panel.tscn.

@onready var _ok_button: Button = %OkButton


func _ready() -> void:
	hide()
	PadMenu.register(self, focus_default)
	EventBus.prep_needs_station_type.connect(_on_needs_station_type)
	EventBus.run_state_loaded.connect(hide)
	EventBus.prep_ended.connect(hide)
	_ok_button.pressed.connect(_on_ok_pressed)


func _on_needs_station_type() -> void:
	if PlaytestContext.skip_presentation:
		return
	AudioManager.play_sfx(UISounds.CLICK)
	show()
	move_to_front()
	focus_default.call_deferred()


## InputManager menu hook.
func focus_default() -> void:
	if visible:
		_ok_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(InputManager.ACTION_BACK)):
		get_viewport().set_input_as_handled()
		_on_ok_pressed()


func _on_ok_pressed() -> void:
	AudioManager.play_sfx(UISounds.CLICK)
	hide()
