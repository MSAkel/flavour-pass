extends Control

## The Night's board clear (Fresh Board Each Day): every card that left the board lifts off, shrinks
## and arcs into the draw pile, row by row with a short stagger, and the pile pulses as each lands.
## Meals go back to the owned Meals instead: they rise a little and fade where they stood.
## Locked cards stay put and flash once. Visual only: NightManager.clear_board already reset the
## board, and RoundFlow moves on when this reports back (EventBus.board_clear_finished).
## Respects game speed, a click skips it, and it frees every card it holds if it leaves the tree.
## Headless and bot runs never reach it (the cards are freed at once). Timings untuned.

const ROW_STAGGER := 0.06
const COLUMN_STAGGER := 0.015
const LIFT_DURATION := 0.08
const FLIGHT_DURATION := 0.3
const LIFT_SCALE := 1.08
const END_SCALE := 0.35
const ARC_HEIGHT := 90.0
const MEAL_RISE := 36.0
const MEAL_FADE_DURATION := 0.3
const KEPT_FLASH := Color(1.45, 1.35, 0.95, 1.0)
const KEPT_FLASH_DURATION := 0.18

var _tween: Tween = null
var _cards: Array[CardIconUI] = []
var _playing := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	EventBus.board_clear_requested.connect(_on_board_clear_requested)


func _on_board_clear_requested(cards: Array[CardIconUI], kept: Array[CardIconUI]) -> void:
	_finish_now()
	if cards.is_empty() and kept.is_empty():
		EventBus.board_clear_finished.emit()
		return
	var pile_center := _pile_center()
	_cards.clear()
	var speed := GameClock.game_speed
	_tween = create_tween()
	_tween.set_parallel(true)
	var longest := 0.0
	for card_ui: CardIconUI in cards:
		if not is_instance_valid(card_ui):
			continue
		var xf := card_ui.get_global_transform_with_canvas()
		var start_scale := xf.get_scale()
		card_ui.reparent(self, false)
		# Scale about the card's center, without moving it on screen.
		var pivot := card_ui.size * 0.5
		card_ui.pivot_offset = pivot
		card_ui.position = xf.origin - pivot * (Vector2.ONE - start_scale)
		card_ui.scale = start_scale
		card_ui.z_index = 10
		_cards.append(card_ui)
		var coords := card_ui.center_coordinates
		var delay := (float(coords.y) * ROW_STAGGER + float(coords.x) * COLUMN_STAGGER) / speed
		var lift := LIFT_DURATION / speed
		var flight := FLIGHT_DURATION / speed
		var start := card_ui.position
		if card_ui.shown_card is MealCard:
			var fade := MEAL_FADE_DURATION / speed
			_tween.tween_property(card_ui, "position:y", start.y - MEAL_RISE, fade).set_delay(delay)
			_tween.tween_property(card_ui, "modulate:a", 0.0, fade).set_delay(delay)
			longest = maxf(longest, delay + fade)
			continue
		var end := pile_center - pivot
		_tween.tween_property(card_ui, "scale", start_scale * LIFT_SCALE, lift).set_delay(delay)
		_tween.tween_method(
			_set_flight_pose.bind(card_ui, start, end, start_scale), 0.0, 1.0, flight
		).set_delay(delay + lift).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_tween.tween_callback(_land.bind(card_ui)).set_delay(delay + lift + flight)
		longest = maxf(longest, delay + lift + flight)
	for card_ui: CardIconUI in kept:
		if not is_instance_valid(card_ui):
			continue
		var flash := KEPT_FLASH_DURATION / speed
		_tween.tween_property(card_ui, "modulate", KEPT_FLASH, flash)
		_tween.tween_property(card_ui, "modulate", Color.WHITE, flash).set_delay(flash)
		longest = maxf(longest, flash * 2.0)
	_tween.tween_callback(_finish_now).set_delay(longest)
	_playing = true
	# A click anywhere skips the rest.
	mouse_filter = Control.MOUSE_FILTER_STOP
	show()


func _gui_input(event: InputEvent) -> void:
	if _playing and event is InputEventMouseButton and event.pressed:
		accept_event()
		_finish_now()


func _set_flight_pose(t: float, card_ui: CardIconUI, start: Vector2, end: Vector2, start_scale: Vector2) -> void:
	if not is_instance_valid(card_ui):
		return
	card_ui.position = start.lerp(end, t) + Vector2(0.0, -sin(t * PI) * ARC_HEIGHT)
	card_ui.scale = (start_scale * LIFT_SCALE).lerp(start_scale * END_SCALE, t)


func _land(card_ui: CardIconUI) -> void:
	if is_instance_valid(card_ui):
		card_ui.hide()
	var hud := get_tree().get_first_node_in_group("deck_hud") as DeckHud
	if hud != null:
		hud.pulse()


## Ends the animation now (its end, a click, or a new clear): frees every flying card and reports back.
func _finish_now() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	for card_ui: CardIconUI in _cards:
		if is_instance_valid(card_ui):
			card_ui.queue_free()
	_cards.clear()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _playing:
		_playing = false
		EventBus.board_clear_finished.emit()


func _pile_center() -> Vector2:
	var hud := get_tree().get_first_node_in_group("deck_hud") as DeckHud
	if hud == null:
		return get_viewport_rect().size
	return hud.get_pile_rect().get_center()
