extends Node

## Headless check of the deck rules on the real run screen (Hand, Day-end gold, Merchant, RoundFlow,
## saves), which the playtest bot skips. Fails on a broken rule or a script error.
##
## godot --headless --path . res://scenes/debug/deck_flow_check.tscn
##
## Plays Pitmaster on a fixed seed: Day 1 opens at Prep (draw PREP_DRAW, play PREP_PLAYS, the rest is
## put away, no Discard), Start Service, then an Hour's plays end it (no pick between Hours), ends an
## Hour early with End Hour, saves, finishes the Day (the Night screen, then the summary leads to the
## Merchant, and the Day pays Gold per different Meal on the board), uses the removal service, checks
## the new Day's Prep reshuffled every pile, continues the saved run mid-Prep, then ends Day 2.

const CHEF_ID := "pitmaster"
const WAIT_LIMIT := 60.0

var _failures: Array[String] = []
var _main: Node = null


func _ready() -> void:
	TutorialManager.hints_enabled = false
	RunSaveManager.delete_save()
	GameManager.selected_chef = ChefRegistry.get_chef_by_id(CHEF_ID)
	RunRng.begin_new_run("DECKFLOW")
	_main = (load(ScenePaths.MAIN) as PackedScene).instantiate()
	get_tree().root.add_child.call_deferred(_main)
	await get_tree().create_timer(1.0).timeout
	await _run()
	RunSaveManager.delete_save()
	if _failures.is_empty():
		print("[deck_flow] PASS")
	else:
		for failure in _failures:
			print("[deck_flow] FAIL %s" % failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	var selection := get_tree().get_first_node_in_group("run_card_selection") as CardSelectionUI
	if hand == null or selection == null:
		_fail("run screen did not load")
		return
	await _wait_until(func() -> bool: return RoundFlow.is_in_prep() and not hand.is_hand_hidden(), "Day 1's Prep hand to show")

	_check(DeckManager.deck_size() == ChefRegistry.get_expected_deck_size(GameManager.selected_chef, DeckManager.kitchen_station_ids),
		"starting deck has %d cards" % DeckManager.deck_size())
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW, "Prep hand holds %d cards" % DeckManager.hand.size())
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.PREP_DRAW and hand.can_end_hour(), "the Prep hand to be dealt")
	_check(not hand.can_discard_hand(), "no Discard in Prep")

	# Prep: its plays put the rest of the hand away. Nothing cooks; Prep waits for Start Service.
	for _play in DeckManager.PREP_PLAYS:
		if not await _play_one(hand):
			return
	await _wait_until(func() -> bool: return DeckManager.hand.is_empty() and hand.is_hand_hidden(), "the Prep hand to be put away")
	_check(RoundFlow.is_in_prep(), "Prep stays open after its plays")
	_check(GameManager.remaining_turns == GameManager.get_max_turns_per_round(), "Prep used no Turn")
	_check(DeckManager.played_pile.size() == DeckManager.PREP_PLAYS, "played pile holds Prep's plays")
	_check(DeckManager.discard_pile.size() == DeckManager.PREP_DRAW - DeckManager.PREP_PLAYS, "Prep's unplayed cards were discarded")
	RunSaveManager.save_current_run()
	var prep_payload: Dictionary = preload("res://scripts/helpers/save/atomic_save_file.gd").read_json_dictionary(RunSaveManager.save_path())
	_check(int((prep_payload.get("round_flow", {}) as Dictionary).get("step", -1)) == RoundFlow.Step.PREP, "a save in Prep records the Prep step")
	_check(hand.can_end_hour(), "Start Service is available in Prep")
	hand.end_hour()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.IDLE and not hand.is_hand_hidden(), "Turn 1's hand to show")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.HOUR_DRAW and hand.can_discard_hand(), "Turn 1's hand to be dealt")
	_check(DeckManager.hand.size() == DeckManager.HOUR_DRAW, "Turn 1 hand holds %d cards" % DeckManager.hand.size())
	_check_meal_pity()
	var played_before := DeckManager.played_pile.size()
	var discarded_before := DeckManager.discard_pile.size()

	# Hour 1: the Hour's plays end it. There is no card pick between Hours: the next hand is drawn.
	for _play in DeckManager.PLAYS_PER_HOUR:
		if not await _play_one(hand):
			return
	await _wait_until(func() -> bool: return GameManager.is_processing_turn, "the Hour 1 to end")
	await _wait_until(func() -> bool: return not GameManager.is_processing_turn and not hand.is_hand_hidden(), "the Hour 2 hand to show")
	_check(not selection.visible, "no card pick between Hours")
	_check(DeckManager.played_pile.size() == played_before + DeckManager.PLAYS_PER_HOUR, "played pile holds the Hour's plays")
	_check(DeckManager.discard_pile.size() == discarded_before + DeckManager.HOUR_DRAW - DeckManager.PLAYS_PER_HOUR, "the Hour's unplayed cards were discarded")
	_check(DeckManager.hand.size() == DeckManager.HOUR_DRAW, "Hour 2 hand holds %d cards" % DeckManager.hand.size())
	_check(_hand_ui_count(hand) == DeckManager.HOUR_DRAW, "Hour 2 hand shows %d cards" % _hand_ui_count(hand))

	# Hour 2: Discard throws the hand away and draws as many new cards, using no play.
	await _wait_until(func() -> bool: return hand.can_discard_hand(), "the Hour 2 deal to land")
	var discards_before := DeckManager.discards_left
	var pile_before := DeckManager.discard_pile.size()
	_check(hand.can_discard_hand(), "Discard is available")
	hand.discard_hand()
	_check(DeckManager.discards_left == discards_before - 1, "Discard used one of the Day's discards")
	_check(DeckManager.discard_pile.size() == pile_before + DeckManager.HOUR_DRAW, "Discard moved the hand to the discard pile")
	_check(DeckManager.hand.size() == DeckManager.HOUR_DRAW, "Discard drew a full new hand")
	_check(DeckManager.plays_left() == DeckManager.PLAYS_PER_HOUR, "Discard used no play")
	# The new hand is dealt once the old one has flown to the chef portrait.
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.HOUR_DRAW and hand.can_end_hour(), "the redrawn hand to show")
	_check(_hand_ids_shown(hand) == _hand_ids(), "the redrawn hand shows the new cards")

	# Hour 2: End Hour with no plays.
	var discard_before := DeckManager.discard_pile.size()
	_check(hand.can_end_hour(), "End Hour is available")
	hand.end_hour()
	await _wait_until(func() -> bool: return GameManager.is_processing_turn, "the Hour 2 to end")
	await _wait_until(func() -> bool: return not GameManager.is_processing_turn and not hand.is_hand_hidden(), "the Hour 3 hand to show")
	# The full starting deck is larger than Hours 1-3 draw, so the discard pile kept every card.
	_check(DeckManager.discard_pile.size() == discard_before + DeckManager.HOUR_DRAW, "End Hour discarded the hand")
	_check(DeckManager.hand.size() == DeckManager.HOUR_DRAW, "Hour 3 hand holds %d cards" % DeckManager.hand.size())

	# Save, then read the deck back from the file.
	RunSaveManager.save_current_run()
	var payload: Dictionary = preload("res://scripts/helpers/save/atomic_save_file.gd").read_json_dictionary(RunSaveManager.save_path())
	var saved_deck: Dictionary = payload.get("deck", {})
	_check((saved_deck.get("hand", []) as Array).size() == DeckManager.HOUR_DRAW, "the save holds the hand")
	var saved_total := 0
	for key: String in ["top_queue", "draw", "hand", "discard", "played"]:
		saved_total += (saved_deck.get(key, []) as Array).size()
	_check(saved_total == DeckManager.deck_size(), "the save holds every deck card (%d of %d)" % [saved_total, DeckManager.deck_size()])

	# End the Day, use the removal service, start the next Day. No card pick between them.
	var deck_before_day_end := DeckManager.deck_size()
	GameManager.debug_meet_round_goal_and_complete()
	var meal_gold: int = int(EconomyManager.last_speed_reward.get("meal_gold", -1))
	var unique_meals := EconomyManager.count_unique_board_meals()
	var expected_meal_gold := EconomyManager.get_unique_meal_day_gold(unique_meals)
	_check(meal_gold == expected_meal_gold,
		"the Day paid %d Gold for %d different Meals (got %d)" % [expected_meal_gold, unique_meals, meal_gold])
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.NIGHT, "the Night")
	# Night 1: one lock. Locking a card keeps it; confirming clears every other card off the board.
	var map := get_tree().get_first_node_in_group("board_group") as Board
	var occupied := map.get_all_cells_with_cards()
	_check(NightManager.lock_limit() == NightManager.START_LOCK_LIMIT, "Night 1 allows %d lock (got %d)" % [NightManager.START_LOCK_LIMIT, NightManager.lock_limit()])
	_check(occupied.size() >= 2, "the board holds cards at the Night")
	var locked_coords := Vector2i(-1, -1)
	var locked_id := ""
	if occupied.size() >= 2:
		locked_coords = occupied[0].coordinates
		locked_id = String(occupied[0].active_tile_card.id)
		_check(NightManager.toggle_lock(map, locked_coords), "a card can be locked at the Night")
		_check(not NightManager.toggle_lock(map, occupied[1].coordinates), "no lock past the limit")
	var deck_before_clear := DeckManager.deck_size()
	await _confirm_night()
	_check(map.get_all_cells_with_cards().size() == 1, "the Night cleared every card but the locked one (%d left)" % map.get_all_cells_with_cards().size())
	var kept_cell := map.map_data.get(locked_coords) as BoardCell
	_check(kept_cell != null and kept_cell.active_tile_card != null and String(kept_cell.active_tile_card.id) == locked_id, "the locked card stayed on its spot")
	_check(DeckManager.deck_size() == deck_before_clear, "the clear kept every deck card")
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.SUMMARY, "the Day summary")
	await _wait_until(func() -> bool: return UiManager.active_panel != null and UiManager.active_panel.visible, "the summary to open after the clear")
	_check(_orphan_clear_cards() == 0, "the board-clear animation freed every card it flew")
	RoundFlow.notify_summary_confirmed()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.MERCHANT, "the Merchant")
	var merchant := get_tree().get_first_node_in_group("run_merchant")
	var viewer := get_tree().get_first_node_in_group("deck_viewer") as DeckViewer
	_check(not selection.visible, "no card pick at the end of the Day")
	_check(DeckManager.deck_size() == deck_before_day_end, "the Day's end added no card")
	# Complete Day ended the Day mid-Hour with a full hand: it must still be put away.
	_check_no_hand_at_merchant(hand, "after a Day ended mid-Hour")
	_check(viewer != null, "the deck viewer exists")
	if viewer != null:
		viewer.open_removal()
		_check(viewer.is_open(), "the removal service opens the deck viewer")
		viewer.close()
	EconomyManager.add(10)
	var size_before_removal := DeckManager.deck_size()
	var price := DeckManager.removal_price()
	var gold_before := EconomyManager.amount
	_check(DeckManager.buy_removal(DeckManager.draw_pile[0]), "the removal service removes a card")
	_check(DeckManager.deck_size() == size_before_removal - 1, "the deck lost one card")
	_check(EconomyManager.amount == gold_before - price, "removal cost %d Gold" % price)
	_check(DeckManager.removal_price() == price + DeckManager.REMOVAL_PRICE_STEP, "a second removal costs more")
	merchant._on_leave_button_pressed()
	await _wait_until(func() -> bool: return RoundFlow.is_in_prep() and not hand.is_hand_hidden(), "Day 2's Prep to start")
	_check(DeckManager.removal_price() == DeckManager.REMOVAL_BASE_PRICE, "removal price resets after the visit")
	_check(DeckManager.played_pile.is_empty(), "the new Day shuffled the played pile back in")
	_check(DeckManager.discard_pile.is_empty(), "the new Day shuffled the discard pile back in")
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW, "Day 2 Prep hand holds %d cards" % DeckManager.hand.size())
	_check(map.get_all_cells_with_cards().size() == 1, "Day 2 starts with only the locked card on the board")

	# Save mid-Prep, leave, and Continue: the deck, hand and Prep must come back as they were.
	RunSaveManager.save_current_run()
	var hand_before := _hand_ids()
	var pity_before := DeckManager.meal_dry_hands()
	var deck_before := DeckManager.deck_size()
	_main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	DeckManager.reset_for_new_run()
	RunSaveManager.continue_run_pending = true
	_main = (load(ScenePaths.MAIN) as PackedScene).instantiate()
	get_tree().root.add_child(_main)
	await get_tree().create_timer(1.0).timeout
	hand = get_tree().get_first_node_in_group("run_hand") as Hand
	await _wait_until(func() -> bool: return hand != null and not hand.is_hand_hidden(), "the continued run's hand to show")
	_check(RoundFlow.is_in_prep(), "Continue resumed in Prep")
	_check(DeckManager.deck_size() == deck_before, "Continue restored %d of %d deck cards" % [DeckManager.deck_size(), deck_before])
	_check(_hand_ids() == hand_before, "Continue restored the hand")
	_check(DeckManager.meal_dry_hands() == pity_before, "Continue restored the Meal pity dry count")
	_check(_hand_ui_count(hand) == hand_before.size(), "the continued hand shows %d cards" % _hand_ui_count(hand))

	# End Day 2: the summary leads straight to the Merchant again.
	selection = get_tree().get_first_node_in_group("run_card_selection") as CardSelectionUI
	var deck_before_day_2_end := DeckManager.deck_size()
	await _wait_until(func() -> bool: return hand.can_end_hour(), "Start Service to be available")
	hand.end_hour()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.IDLE and not hand.is_hand_hidden(), "Day 2's Turn 1")
	GameManager.debug_meet_round_goal_and_complete()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.NIGHT, "the Day 2 Night")
	# Continue mid-Night: the Night screen opens again.
	RunSaveManager.save_current_run()
	_main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	DeckManager.reset_for_new_run()
	RunSaveManager.continue_run_pending = true
	_main = (load(ScenePaths.MAIN) as PackedScene).instantiate()
	get_tree().root.add_child(_main)
	await get_tree().create_timer(1.0).timeout
	hand = get_tree().get_first_node_in_group("run_hand") as Hand
	_check(RoundFlow.is_in_night(), "Continue resumed at the Night")
	await _confirm_night()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.SUMMARY, "the Day 2 summary")
	RoundFlow.notify_summary_confirmed()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.MERCHANT, "the Day 2 Merchant")
	_check(selection == null or not selection.visible, "no card pick at the end of Day 2")
	_check(DeckManager.deck_size() == deck_before_day_2_end, "Day 2's end added no card")

	# Continue at the Merchant from a save that still holds a hand (written before Day end emptied
	# it): the cards go to the discard pile and the hand stays down, so nothing can be played there.
	RunSaveManager.save_current_run()
	var save_file := preload("res://scripts/helpers/save/atomic_save_file.gd")
	var merchant_payload: Dictionary = save_file.read_json_dictionary(RunSaveManager.save_path())
	var merchant_deck: Dictionary = merchant_payload.get("deck", {})
	var draw: Array = merchant_deck.get("draw", [])
	var stale_hand: Array = draw.slice(0, DeckManager.HOUR_DRAW)
	merchant_deck["draw"] = draw.slice(DeckManager.HOUR_DRAW)
	merchant_deck["hand"] = stale_hand
	merchant_payload["deck"] = merchant_deck
	var file := FileAccess.open(RunSaveManager.save_path(), FileAccess.WRITE)
	file.store_string(JSON.stringify(merchant_payload))
	file.close()
	var deck_before_merchant_continue := DeckManager.deck_size()
	_main.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	DeckManager.reset_for_new_run()
	RunSaveManager.continue_run_pending = true
	_main = (load(ScenePaths.MAIN) as PackedScene).instantiate()
	get_tree().root.add_child(_main)
	await get_tree().create_timer(2.0).timeout
	hand = get_tree().get_first_node_in_group("run_hand") as Hand
	_check(RoundFlow.get_step() == RoundFlow.Step.MERCHANT, "Continue resumed at the Merchant")
	_check(DeckManager.deck_size() == deck_before_merchant_continue, "Continue at the Merchant kept every deck card")
	_check_no_hand_at_merchant(hand, "after Continue at the Merchant")
	var continued_merchant := get_tree().get_first_node_in_group("run_merchant")
	if continued_merchant != null:
		continued_merchant.set_board_view(true)
		await get_tree().create_timer(0.5).timeout
		_check_no_hand_at_merchant(hand, "in the Merchant's board view")


## Meal pity rule on hand-built piles: a hand with no Meal arms it, the next hand (an Hour's draw, a
## Discard redraw or the next Day's first hand) gets the first drawable Meal in the draw pile in place
## of its last card, and with no Meal in the draw pile it waits. DeckManager's signals are blocked so
## the Hand scene doesn't deal these test hands, and every pile is put back afterwards.
func _check_meal_pity() -> void:
	var meals: Array[TileCard] = []
	var others: Array[TileCard] = []
	for card: TileCard in DeckManager.all_cards():
		if card is MealCard:
			meals.append(card)
		else:
			others.append(card)
	if meals.size() < 3 or others.size() < 22:
		_fail("Meal pity check needs 3 Meals and 22 other cards (deck has %d and %d)" % [meals.size(), others.size()])
		return
	var snapshot := DeckManager.capture_snapshot()
	var discards_before := DeckManager.discards_left
	var chances_before := DeckManager.meal_pity_chances.duplicate()
	var rolls_before := DeckManager._meal_pity_rolls
	DeckManager.set_block_signals(true)
	# A sure swap after one dry hand, so the cases below don't depend on a roll.
	DeckManager.meal_pity_chances.assign([0.0, 1.0])

	# A hand with no Meal arms the flag and gets no Meal.
	_set_piles(_join(others.slice(0, 6), [meals[0]]), others.slice(6), meals.slice(1), false)
	DeckManager.begin_hour()
	_check(not _holds_meal(DeckManager.hand), "pity: an unarmed hand of non-Meals gets no Meal")
	_check(DeckManager.meal_dry_hands() == 1, "pity: a hand with no Meal counts as dry")
	_check(DeckManager.last_pity_meal == null, "pity: no Meal was swapped in unarmed")

	# Armed: the last card drawn swaps places with the first Meal in the draw pile.
	var pile: Array[TileCard] = others.slice(0, 5)
	pile.append_array([others[5], meals[1], others[6], meals[2]])
	_set_piles(pile, others.slice(7), _join([meals[0]], []), true)
	DeckManager.begin_hour()
	_check(DeckManager.hand.size() == DeckManager.HOUR_DRAW, "pity: the armed hand holds %d cards" % DeckManager.hand.size())
	_check(DeckManager.hand.back() == meals[1], "pity: the first Meal in the draw pile replaced the last card drawn")
	_check(DeckManager.draw_pile == _join([others[5], others[4], others[6], meals[2]], []),
		"pity: the swapped-out card took the Meal's spot, the rest of the pile kept its order")
	_check(DeckManager.last_pity_meal == meals[1], "pity: the swapped-in Meal is reported")
	_check(DeckManager.meal_dry_hands() == 0, "pity: the swap resets the dry count")

	# A hand holding a Meal leaves the flag clear.
	_set_piles(_join([meals[0]], others.slice(0, 8)), others.slice(8), meals.slice(1), false)
	DeckManager.begin_hour()
	_check(DeckManager.meal_dry_hands() == 0, "pity: a hand with a Meal resets the dry count")

	# Discard redraws count as hands: a dry redraw arms it, the next redraw gets a Meal.
	_set_piles(_join(others.slice(0, 17), [meals[0]]), others.slice(17), meals.slice(1), false)
	DeckManager.discards_left = 2
	DeckManager.begin_hour()
	DeckManager._meal_dry_hands = 0
	_check(DeckManager.discard_hand(), "pity: Discard runs")
	_check(DeckManager.meal_dry_hands() == 1 and not _holds_meal(DeckManager.hand), "pity: a Discard redraw with no Meal counts as dry")
	_check(DeckManager.discard_hand(), "pity: a second Discard runs")
	_check(DeckManager.hand.back() == meals[0], "pity: the next Discard redraw gets the Meal")
	_check(DeckManager.meal_dry_hands() == 0, "pity: the Discard swap resets the dry count")

	# The flag survives the new Day's reshuffle and guarantees that Day's first hand.
	_set_piles(others.slice(0, 10), others.slice(10), meals, true)
	DeckManager.start_day()
	DeckManager.begin_hour()
	_check(_holds_meal(DeckManager.hand), "pity: the next Day's first hand holds a Meal")
	_check(DeckManager.meal_dry_hands() == 0, "pity: the next Day's swap resets the dry count")

	# No Meal in the draw pile: nothing happens and the flag waits.
	_set_piles(others.slice(0, 10), others.slice(10), meals, true)
	DeckManager.begin_hour()
	_check(not _holds_meal(DeckManager.hand), "pity: no Meal in the draw pile, no Meal in hand")
	_check(DeckManager.meal_dry_hands() == 2, "pity: no Meal in the draw pile counts as dry")

	# The save keeps the flag.
	var state := DeckManager.capture_run_state()
	_check(int(state.get("meal_dry_hands", 0)) == 2, "pity: the save holds the dry count")
	DeckManager._meal_dry_hands = 0
	DeckManager.apply_run_state(state)
	_check(DeckManager.meal_dry_hands() == 2, "pity: loading the save restores the dry count")

	# The ramp: no help until the chance for this many dry hands comes up.
	DeckManager.meal_pity_chances.assign([0.0, 0.0, 0.0, 1.0])
	_set_piles(others.slice(0, 20), others.slice(20), meals, false)
	DeckManager.draw_pile.append(meals[0])
	DeckManager.played_pile.erase(meals[0])
	for hand_index in 3:
		DeckManager.hand.clear()
		DeckManager.begin_hour()
		_check(not _holds_meal(DeckManager.hand), "pity ramp: dry hand %d gets no Meal at 0%%" % (hand_index + 1))
	_check(DeckManager.meal_dry_hands() == 3, "pity ramp: three dry hands in a row counted")
	DeckManager.hand.clear()
	DeckManager.begin_hour()
	_check(DeckManager.last_pity_meal == meals[0], "pity ramp: the fourth hand rolls the 100%% step and gets the Meal")

	DeckManager.restore_snapshot(snapshot)
	DeckManager.meal_pity_chances.assign(chances_before)
	DeckManager._meal_pity_rolls = rolls_before
	DeckManager.discards_left = discards_before
	DeckManager.set_block_signals(false)


func _join(a: Array, b: Array) -> Array[TileCard]:
	var cards: Array[TileCard] = []
	cards.assign(a + b)
	return cards


func _holds_meal(cards: Array[TileCard]) -> bool:
	for card: TileCard in cards:
		if card is MealCard:
			return true
	return false


## Lays out the deck for a pity case: draw pile in order (top first), the rest in the discard pile
## (the played pile holds extra Meals kept out of the draw), an empty hand.
func _set_piles(draw: Array[TileCard], discard: Array[TileCard], played: Array[TileCard], armed: bool) -> void:
	DeckManager._top_queue.clear()
	DeckManager.draw_pile.assign(draw)
	DeckManager.discard_pile.assign(discard)
	DeckManager.played_pile.assign(played)
	DeckManager.hand.clear()
	DeckManager._day_reshuffle_pending = false
	DeckManager._meal_dry_hands = 1 if armed else 0


## Cards still held by the board-clear animation once it should have finished.
func _orphan_clear_cards() -> int:
	var animator := _main.find_child("BoardClearAnimation", true, false) as Control
	if animator == null:
		return 0
	var count := 0
	for child in animator.get_children():
		if child is CardIconUI and not child.is_queued_for_deletion():
			count += 1
	return count


## Presses the Night screen's confirm button once the Night overlay has handed over to it.
func _confirm_night() -> void:
	var panel := get_tree().get_first_node_in_group("run_night_panel") as Control
	await _wait_until(func() -> bool: return panel != null and panel.visible, "the Night screen to open")
	if panel == null:
		return
	var button := panel.get_node("%ConfirmButton") as Button
	button.pressed.emit()


## Between Days the hand is empty and down, so no card can be hovered, dragged or played.
func _check_no_hand_at_merchant(hand: Hand, when: String) -> void:
	if hand == null:
		_fail("no hand %s" % when)
		return
	_check(DeckManager.hand.is_empty(), "the hand holds %d cards %s" % [DeckManager.hand.size(), when])
	_check(hand.is_hand_hidden(), "the hand is up %s" % when)
	_check(not hand.can_end_hour(), "End Hour is available %s" % when)


func _play_one(hand: Hand) -> bool:
	var map := get_tree().get_first_node_in_group("board_group") as Board
	for card_ui: CardUI in _hand_cards(hand):
		var card := card_ui.card as TileCard
		for cell: BoardCell in map.get_cells_in_trigger_order():
			if card.can_play_on(cell):
				card.play_on(cell, false)
				EventBus.card_played.emit(card_ui)
				card_ui.queue_free()
				await get_tree().create_timer(0.3).timeout
				return true
	_fail("no hand card had a legal spot")
	return false


func _hand_cards(hand: Hand) -> Array[CardUI]:
	var cards: Array[CardUI] = []
	for child in hand.get_children():
		if child is CardUI and not child.is_queued_for_deletion():
			cards.append(child as CardUI)
	return cards


func _hand_ui_count(hand: Hand) -> int:
	return _hand_cards(hand).size()


func _hand_ids() -> Array[String]:
	var ids: Array[String] = []
	for card: TileCard in DeckManager.hand:
		ids.append(String(card.id))
	return ids


func _hand_ids_shown(hand: Hand) -> Array[String]:
	var ids: Array[String] = []
	for card_ui: CardUI in _hand_cards(hand):
		ids.append(String((card_ui.card as TileCard).id))
	return ids


func _wait_until(condition: Callable, what: String) -> void:
	var waited := 0.0
	while not condition.call():
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
		if waited > WAIT_LIMIT:
			_fail("timed out waiting for %s (step %s, processing %s, plays %d, hand %d, paused %s)" % [
				what, RoundFlow.Step.find_key(RoundFlow.get_step()), GameManager.is_processing_turn,
				DeckManager.plays_this_hour, DeckManager.hand.size(), get_tree().paused,
			])
			return


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fail(what)


func _fail(what: String) -> void:
	_failures.append(what)
	print("[deck_flow]   failed: %s" % what)
