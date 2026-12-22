class_name BoardTurnResolver
extends Node

## Turn resolve, queued retriggers, floating text, and garnish FX for Board.

const FLOATING_TEXT_SCENE: PackedScene = preload("res://scenes/animations/floating_text.tscn")
# Pause between tile card activations during turn resolution.
const TILE_ACTIVATION_PACE_DELAY := 0.1
## The pause shrinks toward this as the Turn's trigger streak heats up (ScoreStreak.heat). Untuned.
const PACE_DELAY_MIN := 0.05
## Fallback if the rating panel never reports its score presentation finished.
## Covers in-flight floats landing, the Flavour x Mult merge, and the score hold.
const HOUR_SCORE_PRESENTATION_TIMEOUT := 5.0
## Extra hold on the first Hour score during the tutorial.
const TUTORIAL_SCORE_LINGER := 0.55
## Headless resolves skip animation awaits. Yield every so often so a retrigger storm cannot freeze the process.
const SKIP_PRESENTATION_YIELD_EVERY := 64
## Abort a single tile's retrigger drain after this many activations and dump the board.
const SKIP_PRESENTATION_STORM_LIMIT := 400

var map: Board
## True when skip-presentation aborted a retrigger drain at SKIP_PRESENTATION_STORM_LIMIT.
var aborted_retrigger_storm := false
# Extra card activations queued by support cards. Resolved before tile flow continues.
var pending_trigger_queue: Array[Dictionary] = []
# Remaining chained triggers keyed by the source cell that queued them.
var _trigger_link_pending: Dictionary = {}
# Callbacks to run once the trigger link session from their source cell finishes.
var _after_trigger_link: Dictionary = {}
# First scoring row in a tutorial run holds longer.
var _did_tutorial_product_linger: bool = false
var _skip_presentation_steps := 0
var _storm_resolved := 0
var _storm_counts: Dictionary = {}
var _storm_edges: Dictionary = {}
# True while a fire queued by a technique member is resolving. Reaction technique read this to avoid loops.
var _resolving_technique_trigger := false


func setup(tile_map: Board) -> void:
	map = tile_map
	# Named methods so EventBus drops these when the resolver leaves the tree.
	EventBus.tile_card_garnished.connect(_on_tile_card_garnished)
	EventBus.tile_card_garnish_cleared.connect(_on_tile_card_garnish_cleared)


## Resolves the cooking Station's cards in trigger order when the player ends the turn.
## One Station cooks per Hour, top to bottom (Board.get_cooking_segment). The other Stations'
## cards do not fire, are not retriggered and do not score this Hour.
func resolve_turn() -> void:
	map.cooking_segment = map.get_cooking_segment()
	await _resolve_cooking_station()
	map.cooking_segment = -1


func _resolve_cooking_station() -> void:
	map.dismiss_hover_feedback()
	map.reset_hour_results()
	aborted_retrigger_storm = false
	AudioManager.reset_card_trigger_chops()

	_resolving_technique_trigger = false
	pending_trigger_queue.clear()
	map.guest_cells.clear()
	_clear_trigger_link_sessions()
	_skip_presentation_steps = 0
	ScoreStreak.reset()

	var cells := map.get_cells_in_trigger_order()
	for tile: BoardCell in cells:
		if tile.active_tile_card != null:
			tile.active_tile_card.reset_hour_product_snapshot()
	StationManager.on_hour_started()
	GameManager.chef.on_hour_started()
	# Gifts Meals on the Station above left for this one (Tapenade, Garlic Shrimp, Shrimp Cocktail).
	MealRules.apply_next_station_gifts(map, map.cooking_segment)
	map.refresh_dish_output_chips()

	var active_segment := -1
	for tile: BoardCell in cells:
		var segment_index := map.get_segment_index(tile.coordinates)
		if segment_index != map.cooking_segment:
			continue
		if segment_index != active_segment:
			active_segment = segment_index
			await _start_station_technique(segment_index)

		if _should_bypass_primary_trigger_order_activation(tile):
			if _mark_segment_resolved_if_natural_pass_done(tile):
				await _finish_station_technique(segment_index)
			continue

		await _resolve_card_activation(tile)
		await _wait_for_station_choices()
		await _wait_between_tile_activations()
		if _mark_segment_resolved_if_natural_pass_done(tile):
			await _finish_station_technique(segment_index)

	await _wait_for_station_choices()
	if not PlaytestContext.skip_presentation:
		await _present_hour_score()
	ScoreStreak.reset()
	map._apply_segment_turn_totals_to_game_manager()
	TechniqueManager.turn_ended(map)
	_clear_hour_garnish()
	TechniqueManager.end_hour()
	await GameManager.finish_turn_processing()


## A level 3 or 6 pick still waiting (a free level gave it) holds the Hour until every pick is made.
func _wait_for_station_choices() -> void:
	while StationManager.has_pending_choice():
		await StationManager.choice_resolved


## Techniques act on the cooking Station before its first spot fires.
func _start_station_technique(segment_index: int) -> void:
	if not TechniqueManager.station_started(map, segment_index):
		return
	await _wait_for_activation_animation()
	await _wait_between_tile_activations()


## Station perks, then Techniques, act on the cooking Station once its last spot and retriggers are
## done, the Techniques one seat at a time from the left, so each +Mult and xMult lands in seat order.
func _finish_station_technique(segment_index: int) -> void:
	# Station perks that act on the whole Station (Sauce x1.75 Mult) go first.
	StationManager.on_station_finished(segment_index)
	for slot in TechniqueManager.SLOT_COUNT:
		if not TechniqueManager.station_finished_at(map, segment_index, slot):
			continue
		await _wait_for_activation_animation()
		await _wait_between_tile_activations()


# Resolve one tile: primary activation, then any queued secondary triggers.
func _resolve_card_activation(tile: BoardCell) -> void:
	_reset_storm_tracking()
	await _activate_tile_card_on_tile(tile, 1.0, false)

	while not pending_trigger_queue.is_empty():
		var entry: Dictionary = pending_trigger_queue.pop_front()
		var source_cell: BoardCell = entry.get("source_cell") as BoardCell
		var target_cell := map.get_cell_for_tile_card(entry["card"])
		if target_cell == null or target_cell.active_tile_card == null:
			_resolve_trigger_link_entry(entry)
			continue
		var guest: bool = entry.get("guest", false)
		if guest:
			map.guest_cells.append(target_cell)
		if not _would_activate_tile_card_on_tile(target_cell):
			map.guest_cells.erase(target_cell)
			_resolve_trigger_link_entry(entry)
			continue
		await _wait_between_tile_activations()
		await _activate_tile_card_on_tile(
			target_cell,
			entry["activation_scale"],
			true,
			source_cell,
			int(entry.get("technique_slot", -1)),
		)
		if guest:
			map.guest_cells.erase(target_cell)
		# A Kitchenware trigger counts only once it has resolved (Dairy reads it on later triggers).
		if entry.get("prepared_by_kitchenware", false) and target_cell.active_tile_card == entry["card"]:
			(entry["card"] as TileCard).hour_times_prepared += 1
		_resolve_trigger_link_entry(entry)
		if _note_storm_activation(source_cell, target_cell):
			aborted_retrigger_storm = true
			push_warning("BoardTurnResolver: retrigger storm aborted after %d activations." % SKIP_PRESENTATION_STORM_LIMIT)
			pending_trigger_queue.clear()
			break
		await _yield_if_skip_presentation()


func _reset_storm_tracking() -> void:
	_storm_resolved = 0
	_storm_counts.clear()
	_storm_edges.clear()


## Counts one queued activation. True when the skip-presentation safety cap tripped.
func _note_storm_activation(source_cell: BoardCell, target_cell: BoardCell) -> bool:
	if not PlaytestContext.skip_presentation:
		return false
	_storm_resolved += 1
	var target_id := "?"
	if target_cell != null and target_cell.active_tile_card != null:
		target_id = target_cell.active_tile_card.id
	_storm_counts[target_id] = int(_storm_counts.get(target_id, 0)) + 1
	var source_id := "?"
	if source_cell != null and source_cell.active_tile_card != null:
		source_id = source_cell.active_tile_card.id
	var edge := "%s -> %s" % [source_id, target_id]
	_storm_edges[edge] = int(_storm_edges.get(edge, 0)) + 1
	if _storm_resolved != SKIP_PRESENTATION_STORM_LIMIT:
		return false
	_dump_retrigger_storm()
	return true


func _dump_retrigger_storm() -> void:
	print("[playtest] RETRIGGER STORM round=%d activations=%d queue=%d" % [
		GameManager.current_round,
		_storm_resolved,
		pending_trigger_queue.size(),
	])
	var count_keys: Array = _storm_counts.keys()
	count_keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ca := int(_storm_counts[a])
		var cb := int(_storm_counts[b])
		if ca != cb:
			return ca > cb
		return str(a) < str(b)
	)
	for key: Variant in count_keys:
		print("[playtest]   fired %s x%d" % [str(key), int(_storm_counts[key])])
	var edge_keys: Array = _storm_edges.keys()
	edge_keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ca := int(_storm_edges[a])
		var cb := int(_storm_edges[b])
		if ca != cb:
			return ca > cb
		return str(a) < str(b)
	)
	var shown := 0
	for key: Variant in edge_keys:
		print("[playtest]   edge %s x%d" % [str(key), int(_storm_edges[key])])
		shown += 1
		if shown >= 12:
			break
	if map == null:
		return
	print("[playtest]   board:")
	for cell: BoardCell in map.get_cells_in_trigger_order():
		if cell.active_tile_card == null:
			continue
		print(
			"[playtest]     seg=%d %s %s %s"
			% [
				map.get_segment_index(cell.coordinates),
				str(cell.coordinates),
				cell.active_tile_card.id,
				_card_type_label(cell.active_tile_card),
			]
		)


func _card_type_label(card: TileCard) -> String:
	match card.type:
		TileCard.TileCardType.INGREDIENT:
			return "ingredients"
		TileCard.TileCardType.KITCHENWARE:
			return "kitchenware"
		TileCard.TileCardType.MEAL:
			return "meal"
		_:
			return "other"


func _yield_if_skip_presentation() -> void:
	if not PlaytestContext.skip_presentation:
		return
	_skip_presentation_steps += 1
	if _skip_presentation_steps < SKIP_PRESENTATION_YIELD_EVERY:
		return
	_skip_presentation_steps = 0
	await get_tree().process_frame


func _activate_tile_card_on_tile(
	tile: BoardCell,
	activation_scale: float = 1.0,
	from_trigger: bool = false,
	trigger_source_cell: BoardCell = null,
	technique_slot: int = -1,
) -> void:
	if not _would_activate_tile_card_on_tile(tile):
		return

	activation_scale *= EventManager.get_producer_output_multiplier(tile)

	# Presentation only: each trigger this Turn pops a little harder than the last.
	if not PlaytestContext.skip_presentation:
		ScoreStreak.step()
	if from_trigger and technique_slot >= 0:
		if not PlaytestContext.skip_presentation:
			map.play_technique_bolt(technique_slot, tile)
			tile.play_chained_tile_card_activation_animation()
	elif from_trigger and trigger_source_cell != null:
		if not PlaytestContext.skip_presentation:
			map.trigger_link_overlay.play_bolt(trigger_source_cell, tile)
			tile.play_chained_tile_card_activation_animation()
	elif not PlaytestContext.skip_presentation:
		tile.play_tile_card_activation_animation()
	await _wait_for_activation_animation()

	# A served Meal adds one entry to today's serves: that is the cue for its burst.
	var serves_before := -1
	if not PlaytestContext.skip_presentation and tile.active_tile_card is MealCard:
		serves_before = RunLedger.get_serves_today().size()
	_resolving_technique_trigger = technique_slot >= 0
	tile.apply_tile_card_activation(activation_scale)
	_resolving_technique_trigger = false
	if serves_before >= 0 and RunLedger.get_serves_today().size() > serves_before:
		tile.play_tile_card_serve_burst(from_trigger)
	# A retrigger is a trigger; Station perks that count retriggers hear about it (Fry).
	if from_trigger and tile.active_tile_card != null:
		StationManager.on_card_retriggered(tile, tile.active_tile_card)


func is_resolving_technique_trigger() -> bool:
	return _resolving_technique_trigger


func _should_bypass_primary_trigger_order_activation(tile: BoardCell) -> bool:
	return not map.is_tile_card_active(tile)


## Close the segment once no later tile in that line still has a primary activation waiting.
## Returns true when this call closed it.
func _mark_segment_resolved_if_natural_pass_done(current: BoardCell) -> bool:
	var segment_index := map.get_segment_index(current.coordinates)
	if segment_index < 0:
		return false
	var seen_current := false
	for cell: BoardCell in map.get_cells_in_segment(segment_index):
		if cell == current:
			seen_current = true
			continue
		if not seen_current:
			continue
		if map.is_tile_card_active(cell):
			return false
	return map.mark_segment_resolved(segment_index)


## Every active card can fire, from fire order or from a trigger: a retrigger is a trigger.
func _would_activate_tile_card_on_tile(tile: BoardCell) -> bool:
	return map.is_tile_card_active(tile)


func _wait_for_activation_animation() -> void:
	await _wait_pace(CardIconUI.activation_animation_duration())


func _wait_between_tile_activations() -> void:
	await _wait_pace(lerpf(TILE_ACTIVATION_PACE_DELAY, PACE_DELAY_MIN, ScoreStreak.heat()))


func _wait_pace(duration: float) -> void:
	if PlaytestContext.skip_presentation:
		return
	var timer := GameClock.create_pauseable_timer(duration / GameClock.game_speed)
	while timer.time_left > 0.0:
		if not is_inside_tree():
			return
		await get_tree().process_frame


## Hands the Hour's Flavour x Mult to the rating panel, then waits for its merge and hold.
## Times out so a missed UI signal cannot stall the turn.
func _present_hour_score() -> void:
	var flavour := map.get_hour_flavour()
	var mult := map.get_hour_additive_mult()
	var score := GameManager.compute_hour_turn_contribution(flavour, mult)

	var state := {"done": false}
	var on_finished := func() -> void:
		state.done = true
	EventBus.hour_score_presentation_finished.connect(on_finished)
	var timer := GameClock.create_pauseable_timer(
		HOUR_SCORE_PRESENTATION_TIMEOUT / GameClock.game_speed
	)
	timer.timeout.connect(func() -> void: state.done = true)
	EventBus.hour_score_presentation_requested.emit(flavour, mult, score)
	while not state.done and is_inside_tree():
		await get_tree().process_frame
	if EventBus.hour_score_presentation_finished.is_connected(on_finished):
		EventBus.hour_score_presentation_finished.disconnect(on_finished)

	if score > 0 and _should_linger_on_product():
		await _wait_pace(TUTORIAL_SCORE_LINGER)


## The player's first ever Hour score holds longer so it can be read before the card pick.
func _should_linger_on_product() -> bool:
	if _did_tutorial_product_linger:
		return false
	if not TutorialManager.is_live() or TutorialManager.is_seen(&"card_pick_choose"):
		return false
	_did_tutorial_product_linger = true
	return true


## Removes a placed card from its tile and cancels queued triggers targeting it.
func destroy_placed_tile_card(card: TileCard) -> void:
	var cell := map.get_cell_for_tile_card(card)
	if cell == null:
		return

	cell.remove_tile_card()

	if _after_trigger_link.has(cell):
		_after_trigger_link.erase(cell)

	for i in range(pending_trigger_queue.size() - 1, -1, -1):
		if pending_trigger_queue[i]["card"] == card:
			_resolve_trigger_link_entry(pending_trigger_queue[i])
			pending_trigger_queue.remove_at(i)

	if _trigger_link_pending.has(cell):
		_clear_trigger_link_session(cell)


## Queues extra card activations to resolve before the current tile flow continues.
## technique_slot is set when a technique member, not a seated card, asked for the fire.
## prepared_by_kitchenware marks triggers a Kitchenware gave: each counts in the target's
## hour_times_prepared once it has resolved.
## Returns how many activations were actually queued.
func queue_tile_card_triggers(
	cards: Array[TileCard],
	activation_scales: Array[float] = [],
	source_cell: BoardCell = null,
	technique_slot: int = -1,
	prepared_by_kitchenware: bool = false,
) -> int:
	var queued := 0
	for i in range(cards.size()):
		var target_cell := map.get_cell_for_tile_card(cards[i])
		if target_cell == null or not map.is_tile_card_triggerable(target_cell):
			continue
		# Finished segments stay closed. Do not retrigger cards on them.
		if map.is_segment_resolved(map.get_segment_index(target_cell.coordinates)):
			continue

		var card_scale := 1.0
		if i < activation_scales.size():
			card_scale = activation_scales[i]
		var entry := {
			"card": cards[i],
			"activation_scale": card_scale,
			"source_cell": source_cell,
			"technique_slot": technique_slot,
			"prepared_by_kitchenware": prepared_by_kitchenware,
		}
		pending_trigger_queue.append(entry)
		queued += 1
		if source_cell != null:
			_register_trigger_link_pending(source_cell)
	return queued


## Extra fires requested by the technique member in technique_slot. The bolt starts at that technique member's cell.
func queue_technique_triggers(cards: Array[TileCard], technique_slot: int) -> int:
	return queue_tile_card_triggers(cards, [], null, technique_slot)


## One extra fire for a card on any Station, the cooking one or not (Complimentary Dish): it fires
## as a guest of the cooking Station for that one trigger. Returns 1 when queued.
func queue_guest_trigger(card: TileCard, technique_slot: int) -> int:
	var target_cell := map.get_cell_for_tile_card(card)
	if target_cell == null or not map.is_tile_card_present(target_cell):
		return 0
	pending_trigger_queue.append({
		"card": card,
		"activation_scale": 1.0,
		"source_cell": null,
		"technique_slot": technique_slot,
		"guest": true,
	})
	return 1


## Runs callback after every trigger queued from source_cell resolves.
## Dropped if the card on source_cell is destroyed first.
func run_after_trigger_link(source_cell: BoardCell, callback: Callable) -> void:
	if source_cell == null or not callback.is_valid():
		return
	_after_trigger_link[source_cell] = callback


func _register_trigger_link_pending(source_cell: BoardCell) -> void:
	if source_cell == null:
		return

	var pending_count: int = int(_trigger_link_pending.get(source_cell, 0))
	if pending_count == 0:
		source_cell.start_trigger_link_flash()
	_trigger_link_pending[source_cell] = pending_count + 1


func _resolve_trigger_link_entry(entry: Dictionary) -> void:
	var source_cell: Variant = entry.get("source_cell")
	if source_cell == null or not (source_cell is BoardCell):
		return
	if not _trigger_link_pending.has(source_cell):
		return

	var pending_count: int = int(_trigger_link_pending[source_cell]) - 1
	if pending_count <= 0:
		_clear_trigger_link_session(source_cell)
	else:
		_trigger_link_pending[source_cell] = pending_count


func _clear_trigger_link_session(source_cell: BoardCell) -> void:
	if source_cell == null:
		return
	_trigger_link_pending.erase(source_cell)
	if source_cell.is_on_map():
		source_cell.stop_trigger_link_flash()
	_run_after_trigger_link(source_cell)


func _run_after_trigger_link(source_cell: BoardCell) -> void:
	if not _after_trigger_link.has(source_cell):
		return

	var callback: Callable = _after_trigger_link[source_cell]
	_after_trigger_link.erase(source_cell)
	if callback.is_valid():
		callback.call()


func _clear_trigger_link_sessions() -> void:
	for source_cell: BoardCell in _trigger_link_pending.keys():
		if source_cell != null and source_cell.is_on_map():
			source_cell.stop_trigger_link_flash()
	_trigger_link_pending.clear()
	_after_trigger_link.clear()


## Show floating text at a world position, converted onto the screen-space float layer.
## [param multiplicative] marks an xMult payout: its own colour and size, a short hold, and a
## heavier landing in the rating panel. [param in_place] keeps the text where it appears (Techniques).
func create_floating_text(
	pos: Vector2,
	text: String,
	color: Color = Color.WHITE,
	icon: Texture2D = null,
	target_icon: Texture2D = null,
	garnished: bool = false,
	multiplicative: bool = false,
	in_place: bool = false
) -> void:
	if PlaytestContext.skip_presentation:
		return
	var panel := RatingPanel.find_accepting(get_tree())
	var product := RatingPanel.product_for_float(icon, target_icon)
	var feeds_score := panel != null and product != RatingPanel.Product.NONE
	# A float that feeds the rating panel shows only its number (its color says Flavour or Mult).
	var floating_text := _spawn_floating_text(
		pos, text, color, icon, target_icon, garnished, feeds_score, multiplicative
	)
	if in_place:
		floating_text.hold_in_place()
	if feeds_score:
		floating_text.play_float_and_absorb(panel, product, panel.reserve(product, multiplicative))
	else:
		floating_text.play_float_and_free()


## Garnish and Retrigger feedback: the effect icon flies from the source card to the centre of
## the target card, shrinks a little on the way, then fades out. Cosmetic only: it never delays
## the trigger order. Values untuned.
const EFFECT_FLY_DURATION := 0.35
const EFFECT_FLY_END_SCALE := 0.8
const EFFECT_FLY_FADE := 0.12
const EFFECT_FLY_ICON_SIZE := 44.0
# Garnish flights still on their way, per target BoardCell.
var _garnish_flights_in_air: Dictionary = {}


## Flies icon from from_world to to_world. A Garnish icon aimed at target_cell holds back that card's
## Garnish badge until it lands (see _on_tile_card_garnished).
func create_effect_flight(from_world: Vector2, to_world: Vector2, icon: Texture2D, target_cell: BoardCell = null) -> void:
	if PlaytestContext.skip_presentation or icon == null:
		return
	var holds_badge := target_cell != null and icon == TileCard.ICON_GARNISH
	if holds_badge:
		_garnish_flights_in_air[target_cell] = int(_garnish_flights_in_air.get(target_cell, 0)) + 1
	var sprite := Sprite2D.new()
	sprite.texture = icon
	var base_scale := EFFECT_FLY_ICON_SIZE / maxf(1.0, float(maxi(icon.get_width(), icon.get_height())))
	sprite.scale = Vector2.ONE * base_scale
	sprite.position = _world_to_floating_text_screen(from_world)
	_get_floating_text_layer().add_child(sprite)
	var speed := maxf(0.01, GameClock.game_speed)
	var tween := sprite.create_tween()
	tween.set_parallel(true)
	tween.tween_property(sprite, "position", _world_to_floating_text_screen(to_world), EFFECT_FLY_DURATION / speed)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(sprite, "scale", Vector2.ONE * base_scale * EFFECT_FLY_END_SCALE, EFFECT_FLY_DURATION / speed)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if holds_badge:
		tween.chain().tween_callback(_on_garnish_flight_landed.bind(target_cell))
	tween.chain().tween_property(sprite, "modulate:a", 0.0, EFFECT_FLY_FADE / speed)
	tween.chain().tween_callback(sprite.queue_free)


## True while a Garnish icon is flying to cell (its badge waits for it).
func is_garnish_flight_incoming(cell: BoardCell) -> bool:
	return int(_garnish_flights_in_air.get(cell, 0)) > 0


func _on_garnish_flight_landed(cell: BoardCell) -> void:
	var left := int(_garnish_flights_in_air.get(cell, 0)) - 1
	if left > 0:
		_garnish_flights_in_air[cell] = left
	else:
		_garnish_flights_in_air.erase(cell)
	if is_instance_valid(cell):
		AudioManager.play_sfx(UISounds.GARNISH)
		_show_garnish_badge(cell)


func _spawn_floating_text(
	pos: Vector2,
	text: String,
	color: Color,
	icon: Texture2D = null,
	target_icon: Texture2D = null,
	garnished: bool = false,
	number_only: bool = false,
	multiplicative: bool = false
) -> FloatingText:
	var floating_text := FLOATING_TEXT_SCENE.instantiate() as FloatingText
	floating_text.position = _world_to_floating_text_screen(pos)
	_get_floating_text_layer().add_child(floating_text)
	floating_text.set_text(text, color, icon, target_icon, garnished, number_only, multiplicative)
	return floating_text


## Convert a world-space cell center into CanvasLayer viewport pixels.
func _world_to_floating_text_screen(world_pos: Vector2) -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return world_pos
	return viewport.get_canvas_transform() * world_pos


func _get_floating_text_layer() -> Node:
	var scene := get_tree().current_scene
	if scene != null:
		var layer := scene.get_node_or_null("FloatingTextLayer")
		if layer != null:
			return layer
		return scene
	return map


func _on_tile_card_garnished(card: TileCard) -> void:
	var cell := map.get_cell_for_tile_card(card)
	if cell == null:
		AudioManager.play_sfx(UISounds.GARNISH)
		return

	if not cell.is_on_map() or cell.active_tile_card != card or not card.is_garnished:
		return
	if PlaytestContext.skip_presentation:
		cell.start_garnish_badge(card.garnish_stacks)
		return
	# A card or Technique giving the Garnish flies its icon in right after this, in the same frame.
	# Wait for the frame's end: if a flight is on its way the badge shows when it lands.
	_reveal_garnish_badge.call_deferred(cell)


func _reveal_garnish_badge(cell: BoardCell) -> void:
	if not is_instance_valid(cell) or is_garnish_flight_incoming(cell):
		return
	AudioManager.play_sfx(UISounds.GARNISH)
	_show_garnish_badge(cell)


func _show_garnish_badge(cell: BoardCell) -> void:
	var card := cell.active_tile_card
	if card != null and card.is_garnished:
		cell.start_garnish_badge(card.garnish_stacks)


## Unspent one-shot scale ends with the Hour. A Garnish that boosted its card this Hour spends an
## Hour and is used up when none are left; one that has not boosted anything yet waits for its
## card's next trigger or the end of the Day.
func _clear_hour_garnish() -> void:
	for tile: BoardCell in map.get_all_cells_with_cards():
		var card := tile.active_tile_card
		if card == null:
			continue
		card.end_hour_garnish()
		if card.is_garnished:
			tile.start_garnish_badge(card.garnish_stacks)


func _on_tile_card_garnish_cleared(card: TileCard) -> void:
	var cell := map.get_cell_for_tile_card(card)
	if cell != null:
		cell.stop_garnish_badge()
