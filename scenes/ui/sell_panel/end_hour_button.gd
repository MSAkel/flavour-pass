extends Button

## End Hour, under the chef portrait. Ends the Hour now and discards the cards left in hand.
## Disabled while the hand can't end the Hour (mid-play, between Hours, in menus).
## In Prep it ends the Meals stage (reads prep_meals_text), then starts Service (Hand.end_hour) and
## reads prep_text.

## Label during Service (the scene's text) and during Prep.
@export var prep_text := "Start Service"
@export var prep_meals_text := "Done with Meals"
var _service_text := ""


func _ready() -> void:
	_service_text = text
	pressed.connect(_on_pressed)
	# On a pad, X in the hand area asks to end the Turn (GamepadGameplayController).
	PadPrompt.attach(self, InputManager.ACTION_SELL, PadPrompt.Side.LEFT)


func _process(_delta: float) -> void:
	var hand := _find_hand()
	disabled = hand == null or not hand.can_end_hour()
	var label := _service_text
	if RoundFlow.is_placing_meals():
		label = prep_meals_text
	elif RoundFlow.is_in_prep():
		label = prep_text
	if text != label:
		text = label


func _on_pressed() -> void:
	var hand := _find_hand()
	if hand != null and hand.can_end_hour():
		hand.end_hour()


func _find_hand() -> Hand:
	return get_tree().get_first_node_in_group("run_hand") as Hand
