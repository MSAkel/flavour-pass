extends Control

## Prep (before Turn 1, Fresh Board Each Day): what Prep is for and the Start Service button.
## The hand plays Prep's cards on the board; the End Turn button also starts Service.
## RoundFlow opens it (UiManager.show_prep_panel) and it closes when Prep ends.

@onready var _confirm_button: Button = %ConfirmButton


func _ready() -> void:
	hide()
	UiManager.show_prep_panel.connect(_on_show)
	EventBus.prep_ended.connect(hide)
	EventBus.run_state_loaded.connect(hide)
	_confirm_button.pressed.connect(_on_confirm_pressed)


func _process(_delta: float) -> void:
	if not visible:
		return
	# Prep can also end another way (a debug Day completion): never outlive it.
	if not RoundFlow.is_in_prep():
		hide()
		return
	var hand := _find_hand()
	_confirm_button.disabled = hand == null or not hand.can_end_hour()


func _on_show() -> void:
	if PlaytestContext.skip_presentation:
		return
	show()


func _on_confirm_pressed() -> void:
	var hand := _find_hand()
	if hand != null and hand.can_end_hour():
		hand.end_hour()


func _find_hand() -> Hand:
	return get_tree().get_first_node_in_group("run_hand") as Hand
