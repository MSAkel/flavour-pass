extends Control

## Prep (before Turn 1, Fresh Board Each Day): today's Meal offer (pick 1, reroll, skip), the owned
## Meals (click one, then a Meal slot on the board, to place it; sell for Gold), and Start Service.
## The hand plays Prep's cards on the board; the End Turn button also starts Service.
## RoundFlow opens it (UiManager.show_prep_panel) and it closes when Prep ends.

@export var offer_button_scene: PackedScene
@export var owned_row_scene: PackedScene

@onready var _confirm_button: Button = %ConfirmButton
@onready var _offer_header: Label = %OfferHeader
@onready var _offer_grid: GridContainer = %OfferGrid
@onready var _offer_buttons: HBoxContainer = %OfferButtons
@onready var _reroll_button: Button = %RerollButton
@onready var _skip_button: Button = %SkipButton
@onready var _owned_header: Label = %OwnedHeader
@onready var _owned_list: VBoxContainer = %OwnedList
@onready var _board_button: Button = %BoardButton

var _board_view := false


func _ready() -> void:
	hide()
	PadMenu.register(self, focus_default, _is_pad_active, Callable(), is_board_view_active, set_board_view)
	_board_button.pressed.connect(set_board_view.bind(true))
	UiManager.show_prep_panel.connect(_on_show)
	EventBus.prep_ended.connect(_on_prep_ended)
	EventBus.run_state_loaded.connect(hide)
	_confirm_button.pressed.connect(_on_confirm_pressed)
	_reroll_button.pressed.connect(_on_reroll_pressed)
	_skip_button.pressed.connect(_on_skip_pressed)
	MealManager.offer_changed.connect(_refresh)
	MealManager.owned_changed.connect(_refresh)
	MealManager.selection_changed.connect(_refresh)
	EventBus.gold_changed.connect(func(_amount: int) -> void: _refresh())


func _process(_delta: float) -> void:
	if not visible:
		return
	# Prep can also end another way (a debug Day completion): never outlive it.
	if not RoundFlow.is_in_prep():
		_on_prep_ended()
		return
	var hand := _find_hand()
	_confirm_button.disabled = hand == null or not hand.can_end_hour()


func _on_show() -> void:
	if PlaytestContext.skip_presentation:
		return
	_board_view = false
	_refresh_board_button()
	_refresh()
	show()
	focus_default.call_deferred()


## InputManager menu hook: the first offered Meal, else Start Service.
func focus_default() -> void:
	if not visible:
		return
	for child: Node in _offer_grid.get_children():
		if child is Button and not (child as Button).disabled and not child.is_queued_for_deletion():
			(child as Button).grab_focus()
			return
	_confirm_button.grab_focus()


func _on_prep_ended() -> void:
	MealManager.selected_meal_id = ""
	hide()


func _refresh() -> void:
	if not is_node_ready():
		return
	_refresh_offer()
	_refresh_owned()


func _refresh_offer() -> void:
	for child: Node in _offer_grid.get_children():
		child.queue_free()
	var open := not MealManager.picked_today and not MealManager.offer_ids.is_empty()
	_offer_header.visible = open
	_offer_grid.visible = open
	_offer_buttons.visible = open
	if not open:
		return
	var full := MealManager.owned_ids.size() >= MealManager.MAX_OWNED
	_offer_header.text = "Your Meals are full: sell one to pick" if full else "Pick today's Meal"
	for i in MealManager.offer_ids.size():
		var template := MealManager.template_for(MealManager.offer_ids[i])
		if template == null:
			continue
		var button := offer_button_scene.instantiate() as Button
		button.text = template.name
		button.icon = template.icon
		button.tooltip_text = "%s %s" % [MealRules.family_label(template.family), template.name]
		button.disabled = not MealManager.can_pick()
		button.pressed.connect(_on_offer_pressed.bind(i))
		_offer_grid.add_child(button)
	var price := MealManager.reroll_price()
	if price <= 0:
		_reroll_button.text = "Reroll (free, %d left)" % MealManager.free_rerolls_left
	else:
		_reroll_button.text = "Reroll (%d Gold)" % price
	_reroll_button.disabled = not MealManager.can_reroll()


func _refresh_owned() -> void:
	for child: Node in _owned_list.get_children():
		child.queue_free()
	_owned_header.text = "Your Meals (%d of %d)" % [MealManager.owned_ids.size(), MealManager.MAX_OWNED]
	for meal_id: String in MealManager.owned_ids:
		var template := MealManager.template_for(meal_id)
		if template == null:
			continue
		var row := owned_row_scene.instantiate() as HBoxContainer
		var meal_button := row.get_node("%MealButton") as Button
		var sell_button := row.get_node("%SellButton") as Button
		var placed := MealManager.is_placed(meal_id)
		meal_button.text = template.name + ("  (placed)" if placed else "")
		meal_button.icon = template.icon
		meal_button.set_pressed_no_signal(MealManager.selected_meal_id == meal_id)
		meal_button.pressed.connect(_on_owned_pressed.bind(meal_id))
		sell_button.text = "Sell +%d" % MealManager.SELL_PRICE
		sell_button.pressed.connect(_on_sell_pressed.bind(meal_id))
		_owned_list.add_child(row)


func _on_offer_pressed(index: int) -> void:
	if MealManager.pick_offer(index):
		AudioManager.play_sfx(UISounds.CLICK)


func _on_reroll_pressed() -> void:
	if MealManager.reroll():
		AudioManager.play_sfx(UISounds.CLICK)


func _on_skip_pressed() -> void:
	MealManager.skip_offer()


func _on_owned_pressed(meal_id: String) -> void:
	MealManager.select(meal_id)
	# With a controller, picking a Meal goes straight to the board to choose its slot.
	if InputManager.is_using_gamepad() and not MealManager.selected_meal_id.is_empty():
		set_board_view(true)


func _on_sell_pressed(meal_id: String) -> void:
	if MealManager.selected_meal_id == meal_id:
		MealManager.select("")
	MealManager.sell(meal_id)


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
