extends Control

## The Night screen (Fresh Board Each Day): after the Day's last cook and before the reward screen.
## The board stays in view. Confirming hands back to RoundFlow (notify_night_confirmed).

@onready var _confirm_button: Button = %ConfirmButton


func _ready() -> void:
	hide()
	add_to_group("run_night_panel")
	PadMenu.register(self, focus_default)
	UiManager.show_night_panel.connect(_on_show)
	EventBus.run_state_loaded.connect(hide)
	_confirm_button.pressed.connect(_on_confirm_pressed)


func _on_show() -> void:
	if PlaytestContext.skip_presentation:
		return
	UiManager.show_panel(self)
	call_deferred("focus_default")


## InputManager menu hook.
func focus_default() -> void:
	if visible:
		_confirm_button.grab_focus()


func _on_confirm_pressed() -> void:
	if not RoundFlow.is_in_night():
		return
	hide()
	RoundFlow.notify_night_confirmed()
