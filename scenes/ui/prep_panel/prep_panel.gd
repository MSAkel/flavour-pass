extends Control

## Prep (before Turn 1, Fresh Board Each Day), beside the board once the Meal offer overlay
## (MealOfferOverlay) has closed. It says what to do in each stage (RoundFlow.PrepStage): place the
## Meals from the hand, then up to PREP_PLAYS cards; Done with Meals, then Start Service. The hand's
## End Turn button does the same. RoundFlow opens it (UiManager.show_prep_panel) and it closes when
## Prep ends.

const MEALS_BODY := "Place your Meals from the hand on the Meal slots. Placing a Meal uses no play. Meals stay on the board from Day to Day. Click a placed Meal, then another Meal slot, to move it."
const CARDS_BODY := "Place up to %d cards from your hand. Cards you locked last Night and your Meals are already on the board. Click a placed card that isn't locked, then another spot, to move it. Set each Station's type with the arrows under its badge."
const MEALS_CONFIRM := "Done with Meals"
const CARDS_CONFIRM := "Start Service"

@onready var _confirm_button: Button = %ConfirmButton
@onready var _body: Label = %Body
@onready var _board_button: Button = %BoardButton

var _board_view := false


func _ready() -> void:
	hide()
	PadMenu.register(self, focus_default, _is_pad_active, Callable(), is_board_view_active, set_board_view)
	_board_button.pressed.connect(set_board_view.bind(true))
	UiManager.show_prep_panel.connect(_on_show)
	EventBus.prep_stage_changed.connect(_on_show)
	EventBus.prep_ended.connect(_on_prep_ended)
	EventBus.run_state_loaded.connect(hide)
	_confirm_button.pressed.connect(_on_confirm_pressed)


func _process(_delta: float) -> void:
	if not visible:
		return
	# Prep can also end another way (a debug Day completion): never outlive it.
	if not RoundFlow.is_in_prep():
		_on_prep_ended()
		return
	var hand := _find_hand()
	_confirm_button.disabled = hand == null or not hand.can_end_hour()
	_refresh_text()


## Opens once the Meal offer is settled; stays hidden under the overlay.
func _on_show() -> void:
	if PlaytestContext.skip_presentation or not RoundFlow.is_in_prep() or RoundFlow.is_choosing_meal():
		return
	_board_view = false
	_refresh_board_button()
	_refresh_text()
	show()
	focus_default.call_deferred()


func _refresh_text() -> void:
	var placing_meals := RoundFlow.is_placing_meals()
	var body := MEALS_BODY if placing_meals else CARDS_BODY % DeckManager.PREP_PLAYS
	var confirm := MEALS_CONFIRM if placing_meals else CARDS_CONFIRM
	if _body.text != body:
		_body.text = body
	if _confirm_button.text != confirm:
		_confirm_button.text = confirm


## InputManager menu hook.
func focus_default() -> void:
	if visible:
		_confirm_button.grab_focus()


func _on_prep_ended() -> void:
	hide()


func _on_confirm_pressed() -> void:
	var hand := _find_hand()
	if hand != null and hand.can_end_hour():
		hand.end_hour()


func _find_hand() -> Hand:
	return get_tree().get_first_node_in_group("run_hand") as Hand


#region Pad

## With a controller the panel takes the pad first; "Go to the board" hands it to the board
## (GamepadGameplayController: A clicks a spot, Y works the row), B brings it back. Like the
## Merchant's board view.
func _is_pad_active() -> bool:
	return visible and not _board_view


func is_board_view_active() -> bool:
	return visible and _board_view


func set_board_view(active: bool) -> void:
	if not visible or active == _board_view:
		return
	_board_view = active
	AudioManager.play_sfx(UISounds.CLICK)
	if not active:
		focus_default.call_deferred()


func _refresh_board_button() -> void:
	_board_button.visible = InputManager.is_using_gamepad()

#endregion
