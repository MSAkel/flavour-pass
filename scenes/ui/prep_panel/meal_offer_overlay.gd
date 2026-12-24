class_name MealOfferOverlay
extends Control

## Prep's Meal offer (RoundFlow.PrepStage.OFFER): MealManager's offered Meals as cards with their
## text, over a dimmed screen, like the old card pick. It opens once Prep's cards have been dealt into
## the hand. Picking one closes it and the picked card flies into that hand (Hand.deal_next_from,
## RoundFlow.notify_meal_offer_done); Skip just closes it. Reroll rolls a new offer
## (MealManager.reroll). Show Board hides it to look at the board.
## RoundFlow opens it (UiManager.show_meal_offer), also when a save made mid-offer is continued.

const CARD_UI_SCENE := preload("uid://dt0t3awb0mejg")
const CHOICE_CARD_SCALE := 1.45
const CHOICE_CARD_BASE_SIZE := Vector2(214, 317)
const CARD_FLOAT_HEIGHT := 4.0
const CARD_FLOAT_SWAY_WIDTH := 1.25
const CARD_FLOAT_ROTATION := 0.0045
const CARD_FLOAT_SPEED := 1.4
const CARD_FLOAT_PHASE_OFFSET := 1.85
## Reroll: the old cards scale down quickly, a beat apart, before the new ones scale up. Untuned.
## Size the cards shrink to on a reroll before the new ones grow back. Untuned.
const REROLL_DIP_SCALE := 0.4
const CARD_SCALE_OUT_TIME := 0.18
const CARD_STAGGER_OUT := 0.04
## Longest the offer waits for Prep's cards to land in the hand before opening anyway.
const DEAL_WAIT_CAP := 4.0
## Beat between the last card landing and the offer opening. Untuned.
const OPEN_AFTER_DEAL_DELAY := 0.15
## Intro: text and buttons fade in, then each card scales up, a short beat apart. Untuned.
const INTRO_FADE_TIME := 0.2
const CARD_SCALE_TIME := 0.3
const CARD_STAGGER := 0.08

@onready var _content_panel: Panel = %ContentPanel
@onready var _choices: HBoxContainer = %ChoicesContainer
@onready var _reroll_button: Button = %RerollButton
@onready var _skip_button: Button = %SkipButton
@onready var _show_board_button: Button = %ShowBoardButton
@onready var _show_options_button: Button = %ShowOptionsButton
@onready var _title: Label = $ContentPanel/VBoxContainer/Title
@onready var _buttons: HBoxContainer = $ContentPanel/VBoxContainer/Buttons

var _fade_tween: Tween
var _cards_tween: Tween
## Scale the next card intro starts from (0 on open, the reroll dip after a reroll).
var _intro_start_scale := 0.0

var _float_time := 0.0
var _float_wrappers: Array[Control] = []
## Drops a stale open (the offer settled, or Prep ended, while it waited for the deal).
var _open_token := 0


func _ready() -> void:
	hide()
	set_process(false)
	PadMenu.register(self, focus_default, is_gamepad_menu_active, Callable(), is_board_view_active, set_board_view)
	UiManager.show_meal_offer.connect(_open)
	MealManager.offer_changed.connect(_on_offer_changed)
	EventBus.gold_changed.connect(func(_amount: int) -> void: _update_buttons())
	EventBus.prep_ended.connect(_close)
	EventBus.run_state_loaded.connect(_close)
	InputManager.input_mode_changed.connect(_on_input_mode_changed)
	_reroll_button.pressed.connect(_on_reroll_pressed)
	_skip_button.pressed.connect(_on_skip_pressed)
	_show_board_button.pressed.connect(set_board_view.bind(true))
	_show_options_button.pressed.connect(set_board_view.bind(false))
	PadPrompt.attach(_show_board_button, InputManager.ACTION_ALT, PadPrompt.Side.LEFT)
	PadPrompt.attach(_show_options_button, InputManager.ACTION_ALT, PadPrompt.Side.LEFT)


func _process(delta: float) -> void:
	_float_time += delta * CARD_FLOAT_SPEED
	for index in _float_wrappers.size():
		if is_instance_valid(_float_wrappers[index]):
			_apply_card_float(_float_wrappers[index], index)


func _apply_card_float(float_wrapper: Control, index: int) -> void:
	var phase := _float_time + float(index) * CARD_FLOAT_PHASE_OFFSET
	# Slightly different frequencies keep the motion soft instead of mechanical.
	float_wrapper.position = Vector2(cos(phase * 0.55) * CARD_FLOAT_SWAY_WIDTH, sin(phase) * CARD_FLOAT_HEIGHT)
	float_wrapper.rotation = sin(phase * 0.7) * CARD_FLOAT_ROTATION


func _open() -> void:
	if PlaytestContext.skip_presentation or not RoundFlow.is_choosing_meal():
		return
	_open_token += 1
	var token := _open_token
	await _wait_for_prep_deal()
	if token != _open_token or visible or not RoundFlow.is_choosing_meal():
		return
	_set_board_view(false)
	UiManager.show_panel(self)
	set_process(true)
	_update_buttons()
	_play_intro()
	_build_choices()


## Prep's cards are drawn as it opens: the offer waits until they have landed in the hand.
func _wait_for_prep_deal() -> void:
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	var waited := 0.0
	while is_inside_tree() and hand != null and waited < DEAL_WAIT_CAP \
			and (hand.is_awaiting_intro() or hand.is_dealing()):
		await get_tree().process_frame
		waited += get_process_delta_time()
	if is_inside_tree() and waited > 0.0:
		await get_tree().create_timer(OPEN_AFTER_DEAL_DELAY / GameClock.game_speed).timeout


func _close() -> void:
	_open_token += 1
	if not visible:
		return
	_set_board_view(false)
	set_process(false)
	hide()


func _on_offer_changed() -> void:
	if not visible:
		return
	_update_buttons()
	_build_choices()


#region Intro animation

## Text and buttons fade in quickly, then the cards scale up one by one from the left.
func _play_intro() -> void:
	if _fade_tween != null:
		_fade_tween.kill()
	var speed := maxf(GameClock.game_speed, 0.01)
	var fade_nodes: Array[CanvasItem] = [_title, _buttons, _show_board_button]
	_fade_tween = create_tween().set_parallel(true)
	for node: CanvasItem in fade_nodes:
		node.modulate.a = 0.0
		_fade_tween.tween_property(node, "modulate:a", 1.0, INTRO_FADE_TIME / speed)
	_animate_cards()


## Scales the offered cards from nothing to full size, leftmost first.
func _animate_cards() -> void:
	if _cards_tween != null:
		_cards_tween.kill()
	var speed := maxf(GameClock.game_speed, 0.01)
	_cards_tween = null
	var order := 0
	for wrapper: Control in _float_wrappers:
		if not is_instance_valid(wrapper):
			continue
		if _cards_tween == null:
			_cards_tween = create_tween().set_parallel(true)
		wrapper.scale = Vector2.ONE * _intro_start_scale
		_cards_tween.tween_property(wrapper, "scale", Vector2.ONE, CARD_SCALE_TIME / speed) \
			.set_delay(float(order) * CARD_STAGGER / speed) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		order += 1
	_intro_start_scale = 0.0

#endregion

#region Choices

func _build_choices() -> void:
	# Old cards leave in the same frame the new ones arrive, so the row never collapses and jumps.
	for node: Node in _choices.get_children():
		_choices.remove_child(node)
		node.queue_free()
	if not visible:
		return
	_float_time = 0.0
	_float_wrappers.clear()
	for meal_id: String in MealManager.offer_ids:
		var template := MealManager.template_for(meal_id)
		if template != null:
			_add_choice(template)
	_animate_cards()
	_queue_focus()


func _add_choice(template: MealCard) -> void:
	# The slot reserves the scaled size; the card inside is scaled up.
	var card_slot := Control.new()
	card_slot.custom_minimum_size = CHOICE_CARD_BASE_SIZE * CHOICE_CARD_SCALE
	_choices.add_child(card_slot)
	# A floating wrapper leaves CardUI free to run its own hover animations.
	var float_wrapper := Control.new()
	float_wrapper.name = "FloatWrapper"
	float_wrapper.size = card_slot.custom_minimum_size
	float_wrapper.pivot_offset = float_wrapper.size * 0.5
	float_wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_slot.add_child(float_wrapper)
	_float_wrappers.append(float_wrapper)
	_apply_card_float(float_wrapper, card_slot.get_index())

	var card_ui: CardUI = CARD_UI_SCENE.instantiate()
	float_wrapper.add_child(card_ui)
	card_ui.scale = Vector2.ONE * CHOICE_CARD_SCALE
	card_ui.configure_interaction(CardUI.InteractionMode.CHOICE)
	card_ui.set_card(DeckManager.make_deck_card(template))
	card_ui.action_requested.connect(_on_choice_selected.bind(card_slot))


func _on_choice_selected(card_ui: CardUI, card_slot: Control) -> void:
	if not visible or not RoundFlow.is_choosing_meal():
		return
	var meal_id := card_ui.card.id if card_ui != null and card_ui.card != null else ""
	if not MealManager.pick_offer(card_slot.get_index()):
		return
	AudioManager.play_sfx(UISounds.CLICK)
	# The picked card leaves its spot here and flies into the prep hand.
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	if hand != null and meal_id != "":
		var on_screen := card_ui.get_global_transform_with_canvas()
		hand.deal_next_from(meal_id, on_screen * (card_ui.size * 0.5), on_screen.get_scale().x)
	_finish()


func _on_skip_pressed() -> void:
	if not RoundFlow.is_choosing_meal():
		return
	AudioManager.play_sfx(UISounds.CLICK)
	MealManager.skip_offer()
	_finish()


func _on_reroll_pressed() -> void:
	if not MealManager.can_reroll():
		_update_buttons()
		return
	AudioManager.play_sfx(UISounds.CLICK)
	_reroll_button.disabled = true
	# The old cards dip to REROLL_DIP_SCALE, then the new offer scales up from there in their place.
	if _cards_tween != null:
		_cards_tween.kill()
	var speed := maxf(GameClock.game_speed, 0.01)
	var out_tween: Tween = null
	var order := 0
	for wrapper: Control in _float_wrappers:
		if not is_instance_valid(wrapper):
			continue
		if out_tween == null:
			out_tween = create_tween().set_parallel(true)
		out_tween.tween_property(wrapper, "scale", Vector2.ONE * REROLL_DIP_SCALE, CARD_SCALE_OUT_TIME / speed) \
			.set_delay(float(order) * CARD_STAGGER_OUT / speed) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		order += 1
	if out_tween != null:
		await out_tween.finished
		_intro_start_scale = REROLL_DIP_SCALE
	if not visible or not RoundFlow.is_choosing_meal():
		return
	if MealManager.reroll():
		RunSaveManager.request_autosave()
	else:
		_build_choices()
	_update_buttons()


## The offer is settled: close, then the picked Meal joins the hand.
func _finish() -> void:
	_close()
	RoundFlow.notify_meal_offer_done()


## Free rerolls first, then a Gold price that climbs.
func _update_buttons() -> void:
	if not is_node_ready():
		return
	var price := MealManager.reroll_price()
	if price <= 0:
		_reroll_button.text = "Reroll (%d free)" % MealManager.free_rerolls_left
	else:
		_reroll_button.text = "Reroll - %d %s" % [price, GameTerms.GOLD]
	_reroll_button.disabled = not MealManager.can_reroll()

#endregion

#region Board view and pad

## Hides the offer so the player can look at the board. Does not settle the offer.
func _set_board_view(active: bool) -> void:
	_content_panel.visible = not active
	_show_options_button.visible = active
	mouse_filter = Control.MOUSE_FILTER_IGNORE if active else Control.MOUSE_FILTER_STOP
	_queue_focus()


## _input, not _unhandled_input: the in-run controller reads the same button for Station info.
func _input(event: InputEvent) -> void:
	if not visible or get_viewport().is_input_handled():
		return
	if event.is_action_pressed(InputManager.ACTION_ALT):
		set_board_view(_content_panel.visible)
		get_viewport().set_input_as_handled()


## InputManager menu hook. The board view hands input to the in-run controller.
func is_gamepad_menu_active() -> bool:
	return visible and _content_panel.visible


func is_board_view_active() -> bool:
	return visible and not _content_panel.visible


func set_board_view(active: bool) -> void:
	if not visible or active == is_board_view_active():
		return
	AudioManager.play_sfx(UISounds.CLICK)
	_set_board_view(active)
	if not active:
		# The cards cover the board again: close a tooltip left open on it.
		var board := get_tree().get_first_node_in_group("board_group") as Board
		if board != null:
			board.dismiss_hover_feedback()
		_play_intro()


## InputManager menu hook.
func focus_default() -> void:
	_focus_first_choice()


func _on_input_mode_changed(using_gamepad: bool) -> void:
	if using_gamepad and visible:
		_queue_focus()


func _queue_focus() -> void:
	_focus_first_choice.call_deferred()


## Puts the pad's focus ring on the first offered Meal, else Reroll or Skip. Mouse players are left
## alone.
func _focus_first_choice() -> void:
	if not visible or not InputManager.is_using_gamepad():
		return
	if not _content_panel.visible:
		# The board view belongs to the in-run controller. A focused button would eat its presses.
		get_viewport().gui_release_focus()
		return
	for card_slot: Node in _choices.get_children():
		for wrapper: Node in card_slot.get_children():
			for node: Node in wrapper.get_children():
				if node is CardUI:
					(node as CardUI).grab_focus()
					return
	if not _reroll_button.disabled:
		_reroll_button.grab_focus()
	else:
		_skip_button.grab_focus()

#endregion
