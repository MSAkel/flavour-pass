extends Node

## Headless check of the deck rules on the real run screen (Hand, Day-end gold, Merchant, RoundFlow,
## saves), which the playtest bot skips. Fails on a broken rule or a script error.
##
## godot --headless --path . res://scenes/debug/deck_flow_check.tscn
##
## Plays Pitmaster on a fixed seed: Day 1 opens at Prep (PREP_DRAW cards are dealt, then the Meal offer
## overlay opens over them, the picked Meal joins the same hand and is played onto a Meal slot, then
## PREP_PLAYS plays; the rest stays in the hand but can't be played, no Discard), Start Service puts
## it in the discard pile, then an Hour's plays end it (no pick
## between Hours), ends an Hour early with End Hour, saves, finishes the Day (the Night screen, then the
## summary leads to the Merchant, and the Day pays Gold per different Meal on the board), uses the
## removal service, checks the new Day's Prep reshuffled every pile, skips Day 2's offer, continues the
## saved run while a Meal is in the prep hand, uses Prep's plays (the hand stays, the Meal can still be
## placed), then ends Day 2.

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
	var overlay := _find_meal_offer()
	await _wait_until(func() -> bool: return RoundFlow.is_choosing_meal() and overlay != null and overlay.visible, "Day 1's Meal offer to open")

	var deck_size := DeckManager.deck_size()
	_check(deck_size == ChefRegistry.get_expected_deck_size(GameManager.selected_chef, DeckManager.kitchen_station_ids),
		"starting deck has %d cards" % deck_size)
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW and _hand_ui_count(hand) == DeckManager.PREP_DRAW and not hand.is_dealing(),
		"Prep's %d cards are dealt before the offer opens" % DeckManager.hand.size())
	_check(not hand.can_end_hour(), "Start Service waits while the offer is open")
	await _check_prep_meals(hand, overlay)
	_check(DeckManager.deck_size() == deck_size, "the Meal joined no pile")
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW, "Prep hand holds %d cards" % DeckManager.hand.size())
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.PREP_DRAW and hand.can_end_hour(), "the Prep hand to settle")
	_check(not hand.can_discard_hand(), "no Discard in Prep")
	_check_station_types()
	await _check_station_picker()

	# Prep: its plays leave the rest of the hand up, unplayable, until Start Service. Nothing cooks.
	for _play in DeckManager.PREP_PLAYS:
		if not await _play_one(hand):
			return
	await get_tree().create_timer(0.3).timeout
	_check(RoundFlow.is_in_prep(), "Prep stays open after its plays")
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW - DeckManager.PREP_PLAYS and not hand.is_hand_hidden()
		and _hand_ui_count(hand) == DeckManager.hand.size(), "the rest of the prep hand stays up after its plays")
	_check(DeckManager.discard_pile.is_empty(), "Prep's plays discard nothing")
	_check(not hand.has_pending_auto_end(), "Prep's used plays owe no auto end")
	var handler := (get_tree().get_first_node_in_group("board_group") as Board).card_placement_handler
	await _check_prep_swap(hand, handler)
	_check(GameManager.remaining_turns == GameManager.get_max_turns_per_round(), "Prep used no Turn")
	_check(DeckManager.deck_size() == deck_size - DeckManager.PREP_PLAYS, "Prep's plays left the deck (a board card is the only copy)")
	_check_prep_moves()
	await _check_prep_return(hand)
	RunSaveManager.save_current_run()
	var prep_payload: Dictionary = preload("res://scripts/helpers/save/atomic_save_file.gd").read_json_dictionary(RunSaveManager.save_path())
	_check(int((prep_payload.get("round_flow", {}) as Dictionary).get("step", -1)) == RoundFlow.Step.PREP, "a save in Prep records the Prep step")
	_check(hand.can_end_hour(), "Start Service is available in Prep")
	var unplayed := 0
	for card: TileCard in DeckManager.hand:
		if not (card is MealCard):
			unplayed += 1
	_click_badge(3)
	_check(StationPicker.find_open(get_tree()) != null, "the picker is open as Prep ends")
	hand.end_hour()
	_check(StationPicker.find_open(get_tree()) == null, "the end of Prep closes the picker")
	_check(DeckManager.discard_pile.size() == unplayed, "Start Service discarded Prep's unplayed cards")
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.IDLE and not hand.is_hand_hidden(), "Turn 1's hand to show")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.HOUR_DRAW and hand.can_discard_hand(), "Turn 1's hand to be dealt")
	_check(DeckManager.hand.size() == DeckManager.HOUR_DRAW, "Turn 1 hand holds %d cards" % DeckManager.hand.size())
	var deck_before_hour := DeckManager.deck_size()
	var discarded_before := DeckManager.discard_pile.size()

	# Hour 1: the Hour's plays end it. There is no card pick between Hours: the next hand is drawn.
	for _play in DeckManager.PLAYS_PER_HOUR:
		if not await _play_one(hand):
			return
	await _wait_until(func() -> bool: return GameManager.is_processing_turn, "the Hour 1 to end")
	await _wait_until(func() -> bool: return not GameManager.is_processing_turn and not hand.is_hand_hidden(), "the Hour 2 hand to show")
	_check(not selection.visible, "no card pick between Hours")
	_check(DeckManager.deck_size() == deck_before_hour - DeckManager.PLAYS_PER_HOUR, "the Hour's plays left the deck")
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
	GameManager.debug_meet_round_goal_and_complete()
	var meal_gold: int = int(EconomyManager.last_speed_reward.get("meal_gold", -1))
	var unique_meals := EconomyManager.count_unique_board_meals()
	var expected_meal_gold := EconomyManager.get_unique_meal_day_gold(unique_meals)
	_check(meal_gold == expected_meal_gold,
		"the Day paid %d Gold for %d different Meals (got %d)" % [expected_meal_gold, unique_meals, meal_gold])
	# The Day Complete screen's Gold rows and a Technique's Turn counter survive a save (JSON round trip).
	var reward_before := EconomyManager.last_speed_reward.duplicate()
	EconomyManager.apply_run_state(JSON.parse_string(JSON.stringify(EconomyManager.capture_run_state())) as Dictionary)
	_check(EconomyManager.last_speed_reward == reward_before, "a load keeps the Day's Gold breakdown (%s)" % [EconomyManager.last_speed_reward])
	TechniqueManager._hour_state[0] = {"condiments": 2}
	TechniqueManager.apply_run_state(JSON.parse_string(JSON.stringify(TechniqueManager.capture_run_state())) as Dictionary)
	_check(int(TechniqueManager._hour_state[0].get("condiments", 0)) == 2, "a load keeps this Turn's Technique counters")
	TechniqueManager.end_hour()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.NIGHT, "the Night")
	# Night 1: one lock. Locking a card keeps it; confirming clears every other card off the board
	# but the Meals, which stay on their slots and can't be locked.
	var map := get_tree().get_first_node_in_group("board_group") as Board
	var occupied: Array[BoardCell] = []
	var meal_coords := NightManager.NO_SPOT
	var meal_id := ""
	for occupied_cell: BoardCell in map.get_all_cells_with_cards():
		if occupied_cell.active_tile_card is MealCard:
			meal_coords = occupied_cell.coordinates
			meal_id = String(occupied_cell.active_tile_card.id)
		else:
			occupied.append(occupied_cell)
	_check(meal_coords != NightManager.NO_SPOT, "the Meal is on the board at the Night")
	_check(not NightManager.toggle_lock(map, meal_coords), "a Meal can't be locked")
	_check(not map.click_phase_cell(meal_coords) and not NightManager.is_locked(meal_coords), "a click on a Meal locks nothing")
	_check(NightManager.lock_limit() == NightManager.START_LOCK_LIMIT, "Night 1 allows %d locks (got %d)" % [NightManager.START_LOCK_LIMIT, NightManager.lock_limit()])
	_check(occupied.size() >= 3, "the board holds cards at the Night")
	var locked_coords := Vector2i(-1, -1)
	var locked_id := ""
	if occupied.size() >= 3:
		locked_coords = occupied[0].coordinates
		locked_id = String(occupied[0].active_tile_card.id)
		_check(map.click_phase_cell(locked_coords) and NightManager.is_locked(locked_coords), "a click locks a card at the Night")
		_check(map.click_phase_cell(locked_coords) and not NightManager.is_locked(locked_coords), "a second click unlocks it")
		_check(NightManager.toggle_lock(map, locked_coords), "a card can be locked at the Night")
		_check(NightManager.toggle_lock(map, occupied[1].coordinates), "a second card can be locked on Night 1")
		_check(not NightManager.toggle_lock(map, occupied[2].coordinates), "no lock past the limit")
	_check(NightManager.free_levels_left == StationManager.FREE_LEVELS_PER_NIGHT, "the Night has %d free levels" % StationManager.FREE_LEVELS_PER_NIGHT)
	var grill_level := StationManager.get_type_level("grilling_station")
	_check(NightManager.assign_free_level(0), "a free level goes to a typed Station")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1, "the free level raised the type's level")
	_check(not NightManager.can_take_free_level(0) and not NightManager.assign_free_level(0), "a second free level on the same Station is refused tonight")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1, "the refused level left the type's level alone")
	if StationManager.get_station_type(1) != null:
		var other_level := StationManager.get_level(1)
		_check(NightManager.assign_free_level(1) and StationManager.get_level(1) == other_level + 1, "the second free level goes to a different Station")
	var levels_left := NightManager.free_levels_left
	_check(StationManager.get_station_type(2) == null and not NightManager.can_take_free_level(2) and not NightManager.assign_free_level(2)
		and NightManager.free_levels_left == levels_left, "a Station with no type refuses a free level")
	_check(not StationManager.set_station_type(1, "grilling_station"), "a type can be on one row only")
	_check(StationManager.get_station_type_id(1) != "grilling_station", "the refused type stayed off the second row")
	var deck_before_clear := DeckManager.deck_size()
	var leaving := occupied.size() - (2 if locked_coords != Vector2i(-1, -1) else 0)
	await _confirm_night()
	_check(map.get_all_cells_with_cards().size() == 3, "the Night cleared every card but the locked two and the Meal (%d left)" % map.get_all_cells_with_cards().size())
	var meal_cell := map.map_data.get(meal_coords) as BoardCell
	_check(meal_cell != null and meal_cell.active_tile_card is MealCard and String(meal_cell.active_tile_card.id) == meal_id, "the Meal stayed on its slot through the Night")
	_check(MealManager.owned_ids.size() == 1 and MealManager.unplaced_ids().is_empty(), "the Meal is still owned and placed")
	var kept_cell := map.map_data.get(locked_coords) as BoardCell
	_check(kept_cell != null and kept_cell.active_tile_card != null and String(kept_cell.active_tile_card.id) == locked_id, "the locked card stayed on its spot")
	_check(DeckManager.deck_size() == deck_before_clear + leaving, "the cleared cards went back into the deck (%d of %d)" % [DeckManager.deck_size() - deck_before_clear, leaving])
	_check(not _deck_holds(locked_id), "the locked card is not in the deck")
	var deck_after_clear := DeckManager.deck_size()
	_check_merge_to_upgrade(map)
	_check_replace_and_destroy(map)
	await _check_perks()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.SUMMARY, "the Day summary")
	await _wait_until(func() -> bool: return UiManager.active_panel != null and UiManager.active_panel.visible, "the summary to open after the clear")
	_check(_orphan_clear_cards() == 0, "the board-clear animation freed every card it flew")
	RoundFlow.notify_summary_confirmed()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.MERCHANT, "the Merchant")
	var merchant := get_tree().get_first_node_in_group("run_merchant")
	var viewer := get_tree().get_first_node_in_group("deck_viewer") as DeckViewer
	_check(not selection.visible, "no card pick at the end of the Day")
	_check(DeckManager.deck_size() == deck_after_clear, "the Day's end added no card")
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
	_check(not _deck_holds(locked_id), "the locked card stays out of the deck on the new Day")
	_check(DeckManager.discard_pile.is_empty(), "the new Day shuffled the discard pile back in")
	_check(RoundFlow.is_choosing_meal() and DeckManager.hand.size() == DeckManager.PREP_DRAW, "Day 2's Prep draws its cards and opens on the Meal offer")
	_check(map.get_all_cells_with_cards().size() == 3, "Day 2 starts with only the locked cards and the Meal on the board")
	_check(MealManager.offer_ids.size() == MealManager.OFFER_SIZE and MealManager.can_pick(), "Day 2's Prep offers %d new Meals" % MealManager.offer_ids.size())
	_check(not MealManager.offer_ids.has(MealManager.owned_ids[0]) if not MealManager.owned_ids.is_empty() else true, "the offer leaves out owned Meals")
	var day_2_free := MealManager.free_rerolls_left
	# Take yesterday's Meal off the board, then skip the offer: the Meal comes back to the hand.
	_check(MealManager.unplace(map, map.map_data.get(meal_coords) as BoardCell), "a placed Meal can be taken off the board in Prep")
	_check(MealManager.unplaced_ids() == MealManager.owned_ids, "the Meal taken off stays owned")
	_check(not DeckManager.hand_has_meals(), "a Meal taken off during the offer waits for it to close")
	overlay = _find_meal_offer()
	# A board card hovered as the offer opens: its tooltip must not come up over the offer. The hover
	# delay is stretched so it is still running then, whatever the deal's length.
	var hover_board := get_tree().get_first_node_in_group("board_group") as Board
	var hover_cards := hover_board.get_all_cells_with_cards()
	var hover_timer := hover_board.hover_ui._tile_panel_timer
	_check(not overlay.visible and not hover_cards.is_empty(), "a board card can be hovered before Day 2's offer opens")
	hover_timer.wait_time = 60.0
	if not hover_cards.is_empty():
		hover_board.hover_ui.update_tile_panel_hover((hover_cards[0] as BoardCell).coordinates)
	_check(not hover_timer.is_stopped(), "hovering a board card starts its tooltip delay")
	await _wait_until(func() -> bool: return overlay.visible, "Day 2's Meal offer to open")
	_check(hover_timer.is_stopped() and not hover_board.tile_panel.visible, "the Meal offer cancels the board tooltip")
	hover_timer.wait_time = BoardHoverUI.TILE_PANEL_HOVER_DELAY
	overlay._on_skip_pressed()
	_check(not overlay.visible and RoundFlow.get_prep_stage() == RoundFlow.PrepStage.CARDS, "Skip closes the offer")
	_check(_hand_meal_ids() == MealManager.owned_ids and DeckManager.hand.size() == DeckManager.PREP_DRAW + 1, "the Meal taken off joins the prep hand")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.PREP_DRAW + 1, "the Meal to be dealt (%s shown)" % [_hand_ids_shown(hand)])

	# Save while a Meal is in the prep hand, leave, and Continue: the deck, hand and Prep come back.
	RunSaveManager.save_current_run()
	var hand_before := _hand_ids()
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
	_check(RoundFlow.get_prep_stage() == RoundFlow.PrepStage.CARDS and DeckManager.hand_has_meals(), "Continue resumed with the Meal in the prep hand")
	_check(MealManager.picked_today and MealManager.offer_ids.is_empty(), "Continue kept today's skipped offer")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1 and StationManager.get_station_type_id(0) == "grilling_station", "Continue kept Station types and levels")
	_check(MealManager.free_rerolls_left == day_2_free and MealManager.owned_ids.size() == 1, "Continue kept the owned Meals and rerolls")
	_check(_hand_ui_count(hand) == hand_before.size(), "the continued hand shows %d cards" % _hand_ui_count(hand))
	# Continue in Prep with the Meal on the board: it stays out of the hand (Meals restore before the
	# board, so it reads as unplaced then).
	var restore_map := get_tree().get_first_node_in_group("board_group") as Board
	var restore_meal := MealManager.owned_ids[0]
	DeckManager.drop_meals_from_hand()
	_check(MealManager.place(restore_map, restore_meal, restore_map.map_data.get(meal_coords) as BoardCell), "the Meal goes back on the board")
	_check(not DeckManager.hand_has_meals(), "a placed Meal leaves the prep hand")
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
	await _wait_until(func() -> bool: return hand != null and not hand.is_hand_hidden(), "the continued run's hand to show again")
	restore_map = get_tree().get_first_node_in_group("board_group") as Board
	_check(MealManager.is_placed(restore_meal), "Continue kept the Meal on the board")
	_check(not DeckManager.hand_has_meals(), "Continue deals no placed Meal into the hand (%s)" % [_hand_ids()])
	MealManager.unplace(restore_map, restore_map.map_data.get(meal_coords) as BoardCell)
	_check(_hand_meal_ids() == MealManager.owned_ids, "the Meal taken off rejoins the prep hand")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.hand.size(), "the returned Meal to be dealt")

	# End Day 2: the summary leads straight to the Merchant again.
	selection = get_tree().get_first_node_in_group("run_card_selection") as CardSelectionUI
	var deck_before_day_2_end := DeckManager.deck_size()
	# Prep's plays used up: the hand stays and every card can still be picked up (deck cards only swap).
	var discard_before_prep := DeckManager.discard_pile.size()
	for _play in DeckManager.PREP_PLAYS:
		if not await _play_one(hand, false):
			return
	await get_tree().create_timer(0.3).timeout
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW - DeckManager.PREP_PLAYS + 1 and DeckManager.discard_pile.size() == discard_before_prep,
		"Prep's hand stays whole after its plays (%s)" % [_hand_ids()])
	_check(RoundFlow.is_in_prep() and not hand.is_hand_hidden(), "the hand stays up after Prep's plays")
	var day_2_handler := (get_tree().get_first_node_in_group("board_group") as Board).card_placement_handler
	for card_ui: CardUI in _hand_cards(hand):
		var is_meal := card_ui.card is MealCard
		_check(day_2_handler.can_pick_up(card_ui), "after Prep's plays %s can be picked up" % card_ui.card.id)
		_check(CardPlacementHandler.is_prep_swap_only(card_ui.card as TileCard) != is_meal,
			"after Prep's plays %s %s" % [card_ui.card.id, "places freely" if is_meal else "only swaps"])
	await _wait_until(func() -> bool: return hand.can_end_hour(), "Start Service to be available")
	# Start Service works with no Station type set. The types come back right after.
	var day_2_types: Array[String] = []
	for seg in StationManager.get_station_count():
		day_2_types.append(StationManager.get_station_type_id(seg))
		StationManager.set_station_type(seg, "")
	_check(_typed_rows() == 0, "every row is cleared before Start Service")
	hand.end_hour()
	_check(not RoundFlow.is_in_prep(), "Start Service works with no Station type set")
	for seg in day_2_types.size():
		StationManager.set_station_type(seg, day_2_types[seg])
	_check(DeckManager.discard_pile.size() == discard_before_prep + DeckManager.PREP_DRAW - DeckManager.PREP_PLAYS, "Start Service discarded the prep hand's deck cards")
	_check(MealManager.owned_ids.size() == 1 and MealManager.unplaced_ids().size() == 1, "the unplaced Meal stays owned")
	_check(DeckManager.deck_size() == deck_before_day_2_end - DeckManager.PREP_PLAYS, "the Meal left no card in the deck")
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.IDLE and not hand.is_hand_hidden(), "Day 2's Turn 1")
	GameManager.debug_meet_round_goal_and_complete()
	await _wait_until(func() -> bool: return RoundFlow.get_step() == RoundFlow.Step.NIGHT, "the Day 2 Night")
	# Continue mid-Night: the Night screen opens again, with tonight's free levels as they were.
	_check(NightManager.can_take_free_level(0) and NightManager.free_levels_left == StationManager.FREE_LEVELS_PER_NIGHT, "a new Night gives every Station its free level again")
	_check(NightManager.assign_free_level(0), "the Day 2 Night gives row 0 a free level")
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
	_check(NightManager.free_levels_left == StationManager.FREE_LEVELS_PER_NIGHT - 1 and not NightManager.can_take_free_level(0),
		"Continue mid-Night kept the Station that took a free level tonight")
	if StationManager.get_station_type(1) != null:
		_check(NightManager.can_take_free_level(1), "Continue mid-Night still lets another Station take a free level")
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
	_check_untyped_station()


## Day 1's Prep Meals: an offer of OFFER_SIZE with the chef's signature Meals first, no Meal in the
## deck, a free reroll, the pick on the overlay; the Meal joins the prep hand and is played onto a Meal
## slot with no play used.
func _check_prep_meals(hand: Hand, overlay: MealOfferOverlay) -> void:
	var map := get_tree().get_first_node_in_group("board_group") as Board
	_check(MealManager.owned_ids.is_empty(), "a run starts with no Meals")
	_check(MealManager.offer_ids.size() == MealManager.OFFER_SIZE, "Prep offers %d Meals" % MealManager.offer_ids.size())
	var signature := ChefRegistry.get_signature_meal_ids(GameManager.selected_chef)
	_check(signature.is_empty() or MealManager.offer_ids.slice(0, signature.size()) == signature, "Day 1's offer starts with the signature Meals")
	for card: TileCard in DeckManager.all_cards():
		if card is MealCard:
			_fail("Meal %s is in the deck" % card.id)
			return
	await _wait_until(func() -> bool: return _offer_card_count(overlay) == MealManager.OFFER_SIZE, "the offer's cards to show")
	var gold := EconomyManager.amount
	_check(MealManager.reroll_price() == 0 and MealManager.reroll(), "the first reroll is free")
	_check(EconomyManager.amount == gold and MealManager.free_rerolls_left == MealManager.FREE_REROLLS - 1, "a free reroll costs nothing")
	await _wait_until(func() -> bool: return _offer_card_count(overlay) == MealManager.OFFER_SIZE, "the rerolled offer's cards to show")
	var meal_id := MealManager.offer_ids[0]
	var first_slot := overlay.get_node("%ChoicesContainer").get_child(0) as Control
	var first_card := first_slot.get_node("FloatWrapper").get_child(0) as CardUI
	overlay._on_choice_selected(first_card, first_slot)
	_check(MealManager.owned_ids == [meal_id] and not MealManager.can_pick(), "one pick a Day")
	_check(not overlay.visible and RoundFlow.get_prep_stage() == RoundFlow.PrepStage.CARDS, "the pick closes the offer")
	var last: TileCard = DeckManager.hand.back() if not DeckManager.hand.is_empty() else null
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW + 1 and last is MealCard and last.id == meal_id, "the picked Meal joins the prep hand")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.PREP_DRAW + 1 and hand.can_end_hour(), "the Meal to fly into the hand")
	_check(DeckManager.plays_left() == DeckManager.PREP_PLAYS, "the Meal's arrival used no play")
	# A Station with no type takes any Meal; a typed one only the Meals it is home to.
	_check(_typed_rows() == 0, "Day 1 rows start with no type")
	var meal := MealManager.template_for(meal_id)
	var slot_1 := map.get_meal_slot_coords(1)
	var slot_cell := map.map_data.get(slot_1[0]) as BoardCell if not slot_1.is_empty() else null
	_check(slot_cell != null and meal.can_place_on_tile(slot_cell) and MealManager.can_place(map, meal_id, slot_cell), "a Meal can go on a Station with no type")
	_check(not StationManager.is_meal_home(-1, meal) and not StationManager.is_meal_home(StationManager.get_station_count(), meal), "a row off the board is home to no Meal")
	if not await _play_one(hand, true, 1):
		return
	_check(MealManager.is_placed(meal_id) and DeckManager.plays_this_hour == 0, "a Meal played onto a Station with no type uses no play")
	# Row 1 gets a type home to the Meal (not Grilling: row 0 takes that in _check_station_types).
	var home := ""
	var away := ""
	for station_type: StationType in StationManager.get_station_types():
		if station_type.id == "grilling_station":
			continue
		if home.is_empty() and station_type.is_home_to(meal):
			home = station_type.id
		elif away.is_empty() and not station_type.is_home_to(meal):
			away = station_type.id
	_check(StationManager.set_station_type(1, home), "row 1 takes a type home to the Meal")
	_check(MealManager.is_placed(meal_id) and map.get_segment_index(MealManager.placed_cell(map, meal_id).coordinates) == 1, "the Meal sits on its home Station's Meal slot")
	_check(DeckManager.plays_this_hour == 0, "placing the Meal used no play")
	if not away.is_empty():
		_check(StationManager.set_station_type(1, away) and not MealManager.is_placed(meal_id) and meal_id in _hand_meal_ids(), "a type change sends a Meal no longer at home back to the hand")
		StationManager.set_station_type(1, home)
		await _wait_until(func() -> bool: return not hand.is_dealing(), "the returned Meal to land in the hand")
		if not await _play_one(hand, true, 1):
			return
		_check(MealManager.is_placed(meal_id), "the Meal goes back on its home Station")
	_check(StationManager.set_station_type(1, "") and MealManager.is_placed(meal_id), "clearing a type keeps the Meal on the row")
	StationManager.set_station_type(1, home)


## Rows with a Station type set.
func _typed_rows() -> int:
	var count := 0
	for seg in StationManager.get_station_count():
		if StationManager.get_station_type(seg) != null:
			count += 1
	return count


## A Station with no type (row 2): two Meals from families no type is home to together sit on it, a type
## sends back only the Meal not at home there, and clearing the type keeps the other. A difficulty-locked
## second Meal slot stays locked on it, whatever level its last type had. Runs last: it changes the
## board, the owned Meals and the levels.
func _check_untyped_station() -> void:
	const ROW := 2
	var map := get_tree().get_first_node_in_group("board_group") as Board
	for seg in StationManager.get_station_count():
		StationManager.set_station_type(seg, "")
	for cell: BoardCell in StationManager.meal_cells(ROW):
		MealManager.unplace(map, cell)
	var meat := ""
	var fruit := ""
	for card: TileCard in CardCatalog.tile_cards_pool:
		if card is MealCard and not MealManager.owns(card.id):
			if meat.is_empty() and int((card as MealCard).family) == MealCard.Family.MEAT:
				meat = card.id
			elif fruit.is_empty() and int((card as MealCard).family) == MealCard.Family.FRUIT:
				fruit = card.id
	var type_id := ""
	for station_type: StationType in StationManager.get_station_types():
		var home_to_meat := station_type.is_home_to(MealManager.template_for(meat)) if not meat.is_empty() else false
		var home_to_fruit := station_type.is_home_to(MealManager.template_for(fruit)) if not fruit.is_empty() else false
		_check(not (home_to_meat and home_to_fruit), "no Station type is home to both Meat and Fruit (%s)" % station_type.id)
		if home_to_meat and type_id.is_empty():
			type_id = station_type.id
	if meat.is_empty() or fruit.is_empty() or type_id.is_empty():
		_fail("no Meat Meal, Fruit Meal or Meat Station to test a Station with no type")
		return
	MealManager.owned_ids.append(meat)
	MealManager.owned_ids.append(fruit)
	var slots := map.get_meal_slot_coords(ROW)
	var first := map.map_data.get(slots[0]) as BoardCell
	var second := map.map_data.get(slots[1]) as BoardCell
	_check(MealManager.place(map, meat, first) and MealManager.place(map, fruit, second), "a Meat and a Fruit Meal share a Station with no type")
	_check(StationManager.set_station_type(ROW, type_id) and MealManager.is_placed(meat) and not MealManager.is_placed(fruit) and MealManager.owns(fruit),
		"setting a type returns only the Meal not at home")
	_check(not MealManager.can_place(map, fruit, second), "the returned Meal can't go back on the typed Station")
	_check(StationManager.set_station_type(ROW, "") and MealManager.is_placed(meat), "clearing the type keeps its Meal")
	# The second slot locked by difficulty: shut with no type, open at level 3 of a type, shut again
	# once the type is cleared (its Meal goes back to the player).
	StationManager._stations[ROW].meal_slot_locked = true
	_check(StationManager.is_meal_slot_locked(second.coordinates) and not MealManager.can_place(map, fruit, second), "a locked second slot stays locked with no type")
	StationManager._progress_for(type_id)["free_levels"] = StationManager.MEAL_SLOT_UNLOCK_LEVEL - StationManager.START_LEVEL
	StationManager.set_station_type(ROW, type_id)
	_check(MealManager.place(map, meat, second), "level 3 of a type opens the locked second slot")
	_check(StationManager.set_station_type(ROW, "") and StationManager.is_meal_slot_locked(second.coordinates) and not MealManager.is_placed(meat) and MealManager.owns(meat),
		"clearing the type shuts the slot again and returns its Meal")


## Station types are set in Prep; cards never form or switch one.
func _check_station_types() -> void:
	_check(StationManager.get_station_type(0) == null, "row 0 starts with no type")
	_check(StationManager.set_station_type(0, "grilling_station"), "Prep sets a row's type")
	_check(StationManager.get_station_type_id(0) == "grilling_station" and StationManager.get_level(0) == StationManager.START_LEVEL, "the new type starts at level 1")
	_check(StationManager.get_active_perks(0).all(func(perk: StationPerk) -> bool: return perk is StationPerk), "Stations have no family rules")


## The StationPicker on row 3, by real clicks: a badge click opens and closes it, a line sets the type, a
## type on another row can't be picked, "No station" clears the type, and Esc or a click outside changes
## nothing.
func _check_station_picker() -> void:
	const ROW := 3
	_check(StationPicker.find_open(get_tree()) == null, "the picker starts closed")
	_click_badge(ROW)
	var picker := StationPicker.find_open(get_tree())
	if picker == null:
		_fail("a click on a Station badge opens the picker")
		return
	await _settle_frames()
	_check(picker.get_node("%Rows").get_child_count() == StationManager.get_station_types().size() + 1, "the picker lists No station and every type")
	_check(get_viewport().get_visible_rect().encloses(picker.get_global_rect()), "the picker fits on screen")
	_check(_picker_row(picker, StationManager.get_station_type_id(0)).button.disabled, "a type on another row can't be picked")
	var free_id := ""
	for station_type: StationType in StationManager.get_station_types():
		if not StationManager.is_type_taken(station_type.id):
			free_id = station_type.id
			break
	_click(_picker_row(picker, free_id).button.get_global_rect().get_center())
	_check(StationManager.get_station_type_id(ROW) == free_id, "a click on a line sets the row's type")
	_check(not picker.visible, "picking a type closes the picker")
	_click_badge(ROW)
	_check(picker.visible, "the picker opens again")
	_click_badge(ROW)
	_check(not picker.visible, "a second click on the badge closes it")
	_click_badge(ROW)
	_click_badge(2)
	_check(picker.visible and picker._segment == 2, "a click on another badge moves it there")
	_click(Vector2(4, 4))
	_check(not picker.visible and StationManager.get_station_type(2) == null, "a click outside closes it with no change")
	_click_badge(ROW)
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	get_viewport().push_input(escape)
	_check(not picker.visible and StationManager.get_station_type_id(ROW) == free_id, "Esc closes it with no change")
	_click_badge(ROW)
	await _settle_frames()
	_click(_picker_row(picker, "").button.get_global_rect().get_center())
	_check(StationManager.get_station_type(ROW) == null, "No station clears the type")
	await _check_two_meals_return(ROW)


## A type change that takes neither of a row's two Meals sends both to the hand, once each, and both
## can be picked up once they land. "No station" keeps a Meal on its slot.
func _check_two_meals_return(row: int) -> void:
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	var map := StationManager.get_board()
	var ids: Array[String] = []
	var away_id := ""
	for station_type: StationType in StationManager.get_station_types():
		ids.clear()
		for card: TileCard in CardCatalog.tile_cards_pool:
			if card is MealCard and not MealManager.owns(card.id) and not station_type.is_home_to(card as MealCard) and ids.size() < 2:
				ids.append(card.id)
		if ids.size() == 2 and not StationManager.is_type_taken(station_type.id):
			away_id = station_type.id
			break
	if away_id.is_empty():
		_fail("no Station type is away from two Meals")
		return
	var slots := map.get_meal_slot_coords(row)
	for index in 2:
		# Owned one at a time: an owned Meal off the board is dealt to the hand.
		MealManager.owned_ids.append(ids[index])
		_check(MealManager.place(map, ids[index], map.map_data.get(slots[index]) as BoardCell), "Meal %d goes on the row" % index)
	await _wait_until(func() -> bool: return not hand.is_dealing() and _hand_ui_count(hand) == DeckManager.hand.size(), "the hand to settle")
	var before := DeckManager.hand.size()
	_check(StationManager.set_station_type(row, away_id), "the row takes a type that is home to neither Meal")
	var returned := _hand_meal_ids()
	_check(returned.count(ids[0]) == 1 and returned.count(ids[1]) == 1, "both Meals go back to the hand once each")
	await _wait_until(func() -> bool: return not hand.is_dealing(), "both Meals to land")
	_check(_hand_ui_count(hand) == before + 2 and DeckManager.hand.size() == before + 2, "the hand shows both Meals")
	for card_ui: CardUI in _hand_cards(hand):
		if card_ui.card.id in ids:
			_check(map.card_placement_handler.can_pick_up(card_ui) and card_ui.mouse_filter != Control.MOUSE_FILTER_IGNORE, "a returned Meal can be picked up")
	StationManager.set_station_type(row, "")
	await _check_meal_swap_flight(hand, map.map_data.get(slots[0]) as BoardCell, ids)
	DeckManager.drop_meals_from_hand()
	for meal_id in ids:
		MealManager.owned_ids.erase(meal_id)
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.hand.size() and hand.can_end_hour(), "the test Meals to leave the hand")


## A hand Meal played onto a placed one sends it back to the hand, flying from its slot and not from
## the deck pile. Both ids start in the hand and end there, with cell empty.
func _check_meal_swap_flight(hand: Hand, cell: BoardCell, ids: Array[String]) -> void:
	for meal_id in ids:
		var from_slot := Vector2.INF
		if cell.card_icon_ui != null:
			var icon := cell.card_icon_ui
			from_slot = hand.get_canvas_transform().affine_inverse() * (icon.get_global_transform_with_canvas() * (icon.size * 0.5))
		for card_ui: CardUI in _hand_cards(hand):
			if card_ui.card.id == meal_id:
				(card_ui.card as TileCard).play_on(cell, false)
				EventBus.card_played.emit(card_ui)
				card_ui.queue_free()
				break
		if meal_id == ids[1]:
			# The deal starts a frame later, so its start point is still waiting here.
			var start: Vector2 = hand._deal_origin_points.get(ids[0], Vector2.INF)
			_check(from_slot.is_finite() and start.distance_to(from_slot) < 1.0, "a swapped-out Meal flies from its slot")
		await get_tree().create_timer(0.3).timeout
	_check(cell.active_tile_card != null and cell.active_tile_card.id == ids[1], "the hand Meal takes the slot")
	_check(_hand_meal_ids().count(ids[0]) == 1 and not ids[1] in _hand_meal_ids(), "the swapped-out Meal is back in the hand once")
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the swapped-out Meal to land")
	_check(hand._deal_origin_points.is_empty(), "the swap leaves no flight start behind")
	MealManager.unplace(cell.map, cell)
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the test Meal to land")


func _picker_row(picker: StationPicker, type_id: String) -> StationPickerRow:
	for row: StationPickerRow in picker.get_node("%Rows").get_children():
		if row.type_id == type_id:
			return row
	return null


func _click_badge(row: int) -> void:
	_click(StationManager.get_board().get_station_badge_screen_rect(row).get_center())


## A real left click (press and release) at a viewport position.
func _click(point: Vector2) -> void:
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = point
		click.global_position = point
		get_viewport().push_input(click, true)


func _settle_frames() -> void:
	for _frame in 4:
		await get_tree().process_frame


func _find_meal_offer() -> MealOfferOverlay:
	return _find_node_of(get_tree().root, "MealOfferOverlay") as MealOfferOverlay


func _find_node_of(node: Node, node_name: String) -> Node:
	if node.name == node_name:
		return node
	for child: Node in node.get_children():
		var found := _find_node_of(child, node_name)
		if found != null:
			return found
	return null


func _offer_card_count(overlay: MealOfferOverlay) -> int:
	var count := 0
	for card_slot: Node in overlay.get_node("%ChoicesContainer").get_children():
		if not card_slot.is_queued_for_deletion() and card_slot.has_node("FloatWrapper"):
			count += 1
	return count


## Prep moves (Board.move_in_prep): clicking a placed Meal twice never takes it off; a Meal moves only
## between Meal slots and a card only between regular spots; cards move to an empty spot or swap; a
## locked card never moves and nothing swaps onto it. Every move is undone before returning.
func _check_prep_moves() -> void:
	var map := get_tree().get_first_node_in_group("board_group") as Board
	var meal_cell: BoardCell = null
	var cards: Array[BoardCell] = []
	for cell: BoardCell in map.get_all_cells_with_cards():
		if cell.active_tile_card is MealCard:
			meal_cell = cell
		else:
			cards.append(cell)
	_check(meal_cell != null and cards.size() >= 2, "Prep's board holds a Meal and two cards")
	if meal_cell == null or cards.size() < 2:
		return
	var meal_id := String(meal_cell.active_tile_card.id)
	var placed_before := map.get_all_cells_with_cards().size()
	_check(map.click_phase_cell(meal_cell.coordinates) and map.get_prep_move_pick() == meal_cell.coordinates, "a click picks a placed Meal in Prep")
	map.click_phase_cell(meal_cell.coordinates)
	_check(map.get_prep_move_pick() == Vector2i(-1, -1), "a second click on the picked Meal drops the pick")
	_check(meal_cell.active_tile_card is MealCard and MealManager.unplaced_ids().is_empty(), "clicking a placed Meal twice keeps it on the board")

	var empty_slot: BoardCell = null
	var empty_spot: BoardCell = null
	for cell: BoardCell in map.map_data.values():
		if cell.active_tile_card != null:
			continue
		if empty_slot == null and map.can_move_in_prep_to(meal_cell, cell):
			empty_slot = cell
		if empty_spot == null and map.can_move_in_prep_to(cards[0], cell):
			empty_spot = cell
	_check(empty_slot != null and map.is_meal_slot(empty_slot.coordinates) and map.move_in_prep(meal_cell, empty_slot), "a placed Meal moves to an empty Meal slot")
	if empty_slot != null:
		_check(MealManager.placed_cell(map, meal_id) == empty_slot and meal_cell.active_tile_card == null, "the moved Meal left its old slot")
		map.move_in_prep(empty_slot, meal_cell)
	_check(not map.can_move_in_prep_to(meal_cell, cards[0]), "a Meal can't move onto a regular spot")
	_check(not map.can_move_in_prep_to(cards[0], meal_cell), "a card can't move onto a Meal slot")

	var card_a := cards[0]
	var card_b := cards[1]
	var id_a := String(card_a.active_tile_card.id)
	var id_b := String(card_b.active_tile_card.id)
	_check(empty_spot != null and not map.is_meal_slot(empty_spot.coordinates) and map.move_in_prep(card_a, empty_spot), "a Prep card moves to an empty spot")
	if empty_spot != null:
		_check(empty_spot.active_tile_card != null and String(empty_spot.active_tile_card.id) == id_a and card_a.active_tile_card == null, "the moved card left its old spot")
		map.move_in_prep(empty_spot, card_a)
	_check(map.move_in_prep(card_a, card_b), "two Prep cards swap spots")
	_check(card_a.active_tile_card != null and String(card_a.active_tile_card.id) == id_b and card_b.active_tile_card != null and String(card_b.active_tile_card.id) == id_a, "the swap traded the two cards")
	map.move_in_prep(card_a, card_b)

	NightManager.locked_coords.append(card_a.coordinates)
	_check(not map.can_move_in_prep(card_a) and not map.click_phase_cell(card_a.coordinates), "a locked card can't be picked to move")
	_check(not map.can_move_in_prep_to(card_b, card_a), "nothing swaps onto a locked card")
	NightManager.locked_coords.erase(card_a.coordinates)
	_check(map.get_all_cells_with_cards().size() == placed_before and String(card_a.active_tile_card.id) == id_a, "Prep moves kept every card on the board")


## Prep returns (Board.return_prep_card_to_hand, a right click): a card placed this Prep goes back to
## the hand and gives its play back; a placed Meal goes back to the hand, still owned; a locked card
## stays. Both are played back onto their spots before returning.
## Prep's plays are used: a deck card can still be picked up but only swaps with a card placed this
## Prep, which goes back to the hand; an empty spot refuses it. Plays and hand size stay the same.
func _check_prep_swap(hand: Hand, handler: CardPlacementHandler) -> void:
	var map := handler.tile_map
	var swap_ui: CardUI = null
	for card_ui: CardUI in _hand_cards(hand):
		if not (card_ui.card is MealCard):
			swap_ui = card_ui
			break
	if swap_ui == null:
		# Prep can play its whole draw (PREP_DRAW == PREP_PLAYS), so the check draws one more deck
		# card into the hand itself to test the swap.
		var extra := DeckManager._draw_one()
		if extra != null:
			DeckManager.hand.append(extra)
			DeckManager.piles_changed.emit()
			var drawn: Array[TileCard] = [extra]
			DeckManager.cards_drawn.emit(drawn)
			await _wait_until(func() -> bool: return not hand.is_dealing() and _hand_ui_count(hand) == DeckManager.hand.size(), "the extra card to land in the hand")
			for card_ui: CardUI in _hand_cards(hand):
				if card_ui.card == extra:
					swap_ui = card_ui
	if swap_ui == null:
		_fail("no deck card left in the prep hand to swap")
		return
	var card := swap_ui.card as TileCard
	_check(handler.can_pick_up(swap_ui) and CardPlacementHandler.is_prep_swap_only(card),
		"a deck card can still be picked up once Prep's plays are used, to swap")
	var empty_cell: BoardCell = null
	var swap_cell: BoardCell = null
	for cell: BoardCell in map.get_cells_in_trigger_order():
		if cell.active_tile_card == null and empty_cell == null and card.can_play_on(cell):
			empty_cell = cell
		elif swap_cell == null and handler.can_prep_swap_onto(card, cell):
			swap_cell = cell
	_check(empty_cell == null or not handler.can_prep_swap_onto(card, empty_cell), "with no Prep plays left an empty spot refuses a deck card")
	if swap_cell == null:
		_fail("no Prep card to swap with")
		return
	var old_id := String(swap_cell.active_tile_card.id)
	var hand_before := DeckManager.hand.size()
	_check(handler.swap_out_prep_card(swap_cell) and swap_cell.active_tile_card == null, "a swap takes the Prep card off its spot")
	card.play_on(swap_cell, false)
	EventBus.card_played.emit(swap_ui)
	swap_ui.queue_free()
	await get_tree().create_timer(0.3).timeout
	_check(swap_cell.active_tile_card != null and String(swap_cell.active_tile_card.id) == String(card.id)
		and old_id in _hand_ids() and DeckManager.hand.size() == hand_before and DeckManager.plays_left() == 0,
		"a swap puts the hand card on the spot and the Prep card back in the hand, using no extra play")
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the swapped card to land in the hand")


func _check_prep_return(hand: Hand) -> void:
	var map := get_tree().get_first_node_in_group("board_group") as Board
	var meal_cell: BoardCell = null
	var card_cell: BoardCell = null
	for cell: BoardCell in map.get_all_cells_with_cards():
		if cell.active_tile_card is MealCard:
			meal_cell = cell
		elif card_cell == null:
			card_cell = cell
	if meal_cell == null or card_cell == null:
		_fail("Prep's board holds no Meal or card to return")
		return
	var hand_before := DeckManager.hand.size()
	var deck_before := DeckManager.deck_size()
	var card_id := String(card_cell.active_tile_card.id)

	NightManager.locked_coords.append(card_cell.coordinates)
	_check(not map.return_prep_card_to_hand(card_cell) and card_cell.active_tile_card != null, "a locked card can't go back to the hand")
	NightManager.locked_coords.erase(card_cell.coordinates)

	_check(map.return_prep_card_to_hand(card_cell) and card_cell.active_tile_card == null, "a right click takes a Prep card off the board")
	_check(DeckManager.hand.size() == hand_before + 1 and DeckManager.plays_left() == 1 and DeckManager.deck_size() == deck_before + 1,
		"the returned card is back in the hand and its play is given back")
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the returned card to land in the hand")
	var returned: CardUI = null
	for card_ui: CardUI in _hand_cards(hand):
		if card_ui.card is TileCard and String(card_ui.card.id) == card_id:
			returned = card_ui
	_check(returned != null and map.card_placement_handler.can_pick_up(returned), "the returned card shows in the hand and can be played again")
	if returned != null:
		(returned.card as TileCard).play_on(card_cell, false)
		EventBus.card_played.emit(returned)
		returned.queue_free()
		await get_tree().create_timer(0.3).timeout
	_check(card_cell.active_tile_card != null and DeckManager.plays_left() == 0 and DeckManager.hand.size() == hand_before,
		"playing the returned card again uses the play")

	await _check_prep_unmerge(map, hand, card_cell)

	var meal_id := String(meal_cell.active_tile_card.id)
	_check(map.return_prep_card_to_hand(meal_cell) and meal_cell.active_tile_card == null, "a right click takes a placed Meal off the board")
	_check(MealManager.owns(meal_id) and meal_id in MealManager.unplaced_ids() and DeckManager.plays_left() == 0, "the returned Meal stays owned and uses no play")
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the returned Meal to land in the hand")
	var meal_ui: CardUI = null
	for card_ui: CardUI in _hand_cards(hand):
		if card_ui.card is MealCard and String(card_ui.card.id) == meal_id:
			meal_ui = card_ui
	_check(meal_ui != null, "the returned Meal is back in the hand")
	if meal_ui != null:
		(meal_ui.card as TileCard).play_on(meal_cell, false)
		EventBus.card_played.emit(meal_ui)
		meal_ui.queue_free()
		await get_tree().create_timer(0.3).timeout
	_check(MealManager.placed_cell(map, meal_id) == meal_cell and DeckManager.hand.size() == hand_before, "the returned Meal goes back on its slot")


## Prep unmerge: a copy merged onto a locked card this Prep comes back off it with a right click,
## the locked card stays on the board, locked and regular again, and the play is given back. A second
## right click does nothing. Plays, hand and board are as they were before returning.
func _check_prep_unmerge(map: Board, hand: Hand, card_cell: BoardCell) -> void:
	var hand_before := DeckManager.hand.size()
	# Free a Prep play: card_cell's card goes back to the hand for the check, and is played again after.
	var card_id := String(card_cell.active_tile_card.id)
	map.return_prep_card_to_hand(card_cell)
	var target: BoardCell = null
	for cell: BoardCell in map.get_all_cells_with_cards():
		if not (cell.active_tile_card is MealCard) and cell.active_tile_card.can_upgrade():
			target = cell
			break
	if target == null:
		_fail("Prep's board holds no card to merge onto")
		return
	var copy := DeckManager.gain_card(CardCatalog.get_tile_card_by_id(target.active_tile_card.id), DeckManager.Source.DEBUG)
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the merge copy to land in the hand")
	var copy_ui := _hand_card_of(hand, copy)
	NightManager.locked_coords.append(target.coordinates)
	if copy_ui != null:
		copy.play_on(target, false)
		EventBus.card_played.emit(copy_ui)
		copy_ui.queue_free()
		await get_tree().create_timer(0.3).timeout
	var seated := target.active_tile_card
	_check(seated.upgraded and seated.merged_in_prep and DeckManager.plays_left() == 0, "a copy merged onto a locked card in Prep upgrades it")
	_check(map.return_prep_card_to_hand(target), "a right click undoes a Prep merge")
	_check(target.active_tile_card == seated and not seated.upgraded and not seated.merged_in_prep and NightManager.is_locked(target.coordinates),
		"the locked card stays on the board, locked and regular again")
	_check(DeckManager.plays_left() == 1, "undoing the merge gives the play back")
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the unmerged copy to land in the hand")
	var back_ui: CardUI = null
	for card_ui: CardUI in _hand_cards(hand):
		if card_ui.card is TileCard and String(card_ui.card.id) == String(seated.id) and not (card_ui.card as TileCard).upgraded:
			back_ui = card_ui
	_check(back_ui != null, "the merged copy is back in the hand, regular")
	_check(not map.return_prep_card_to_hand(target) and target.active_tile_card == seated, "a second right click leaves the locked card")
	NightManager.locked_coords.erase(target.coordinates)
	if back_ui != null:
		DeckManager.remove_card(back_ui.card as TileCard)
		back_ui.queue_free()
	# Play the card taken back at the start onto its spot again.
	await _wait_until(func() -> bool: return not hand.is_dealing(), "the returned card to land in the hand")
	for card_ui: CardUI in _hand_cards(hand):
		if card_ui.card is TileCard and String(card_ui.card.id) == card_id:
			(card_ui.card as TileCard).play_on(card_cell, false)
			EventBus.card_played.emit(card_ui)
			card_ui.queue_free()
			break
	await get_tree().create_timer(0.3).timeout
	_check(DeckManager.hand.size() == hand_before and DeckManager.plays_left() == 0 and card_cell.active_tile_card != null,
		"the unmerge check left the hand and plays as they were")


func _hand_card_of(hand: Hand, card: TileCard) -> CardUI:
	for card_ui: CardUI in _hand_cards(hand):
		if card_ui.card == card:
			return card_ui
	return null


## Merging on hand-built cards: one copy played onto its board copy upgrades it at once, a
## upgraded card takes no more copies, and it stays upgraded when it goes back to the deck.
func _check_merge_to_upgrade(map: Board) -> void:
	var cell := _free_spot(map)
	var template := _ingredient_for(cell)
	_check(cell != null and template != null, "a spot and an Ingredient for the merge check")
	if cell == null or template == null:
		return
	DeckManager.make_deck_card(template).play_on(cell, false)
	_check(not cell.active_tile_card.is_upgraded(), "a placed card starts regular")
	DeckManager.make_deck_card(template).play_on(cell, false)
	_check(cell.active_tile_card.is_upgraded(), "one copy merged onto it upgrades the card")
	_check(not DeckManager.make_deck_card(template).can_play_on(cell), "no merging onto a upgraded card")
	_check(not DeckManager.make_deck_card(template).upgraded, "other copies of the card stay regular")
	_check(is_equal_approx(cell.active_tile_card.upgrade_output_scale(), TileCard.UPGRADED_INGREDIENT_SCALE), "a upgraded Ingredient scales its output")
	var discard_before := DeckManager.discard_pile.size()
	CondimentBoardEffects.return_placed_to_deck(cell, DeckManager.Destination.DISCARD)
	var returned: TileCard = DeckManager.discard_pile.back() if DeckManager.discard_pile.size() == discard_before + 1 else null
	_check(cell.active_tile_card == null and returned != null and returned.id == template.id and returned.is_upgraded(),
		"a upgraded card going back to the deck stays upgraded")
	if returned != null:
		DeckManager.discard_pile.erase(returned)


## A different card can't go on a placed one (with REPLACE_ENABLED it sends the old one to the discard
## pile); Bin It destroys a board card for good.
func _check_replace_and_destroy(map: Board) -> void:
	var cell := _free_spot(map)
	var first := _ingredient_for(cell)
	var second: TileCard = null
	for card: TileCard in CardCatalog.get_draw_pool():
		if card.type == TileCard.TileCardType.INGREDIENT and first != null and card.id != first.id and cell != null and card.can_place_on_tile(cell):
			second = card
			break
	_check(cell != null and first != null and second != null, "a spot and two Ingredients for the replace check")
	if cell == null or first == null or second == null:
		return
	DeckManager.make_deck_card(first).play_on(cell, false)
	var deck_size := DeckManager.deck_size()
	var second_card := DeckManager.make_deck_card(second)
	if TileCard.REPLACE_ENABLED:
		_check(second_card.get_overplay(cell) == TileCard.Overplay.REPLACE, "a different card replaces a placed one")
		second_card.play_on(cell, false)
		var old: TileCard = DeckManager.discard_pile.back() if not DeckManager.discard_pile.is_empty() else null
		_check(DeckManager.deck_size() == deck_size + 1 and old != null and old.id == first.id, "the replaced card went to the discard pile")
		if old != null:
			DeckManager.discard_pile.erase(old)
	else:
		_check(second_card.get_overplay(cell) == TileCard.Overplay.NONE and not second_card.can_play_on(cell),
			"a different card can't be played onto a placed one")
	deck_size = DeckManager.deck_size()
	_check(CondimentBoardEffects.bin_it(cell) and cell.active_tile_card == null, "Bin It takes the card off the board")
	_check(DeckManager.deck_size() == deck_size, "a destroyed card does not come back to the deck")


func _free_spot(map: Board) -> BoardCell:
	for candidate: BoardCell in map.get_cells_in_trigger_order():
		if candidate.active_tile_card == null and not map.is_meal_slot(candidate.coordinates) and not candidate.is_placement_blocked():
			return candidate
	return null


func _ingredient_for(cell: BoardCell) -> TileCard:
	if cell == null:
		return null
	for card: TileCard in CardCatalog.get_draw_pool():
		if card.type == TileCard.TileCardType.INGREDIENT and card.can_place_on_tile(cell):
			return card
	return null


func _deck_holds(card_id: String) -> bool:
	for card: TileCard in DeckManager.all_cards():
		if String(card.id) == card_id:
			return true
	return false


## Perks: a Station type reaching level 3 asks for a pick (StationPerkPick) and keeps it as a perk.
## The event-Day pick (EventPerks): offered after event Days but the last, OFFER_SIZE event perks, and
## the perks' effects (each is taken off again, so the rest of the check sees the run as it was).
func _check_perks() -> void:
	var owned_before := PerkManager.owned_ids.duplicate()
	var picker := _find_node_of(get_tree().root, "StationPerkPick") as StationPerkPick
	var bar_level := StationManager.get_type_level("bar_station")
	StationManager.add_free_level("bar_station", StationManager.CHOICE_LEVEL - bar_level)
	var offered := StationManager.get_pending_choice_perk_ids()
	_check(StationManager.has_pending_choice() and StationManager.get_pending_choice_level() == StationManager.CHOICE_LEVEL and offered.size() >= 2, "reaching level 3 asks for a perk pick")
	_check(picker != null and picker.visible, "the level 3 pick opens")
	if picker != null and picker.visible and not offered.is_empty():
		(picker.get_node("%Options").get_child(0) as PerkOption).picked.emit()
		# The taken card flies into its Station's badge (PerkPickFlight) before the pick is kept.
		await _wait_until(func() -> bool: return not picker.visible, "the level 3 pick's flight")
		_check(not StationManager.has_pending_choice() and not picker.visible and PerkManager.has(offered[0]), "the level 3 pick keeps a perk")
		StationManager.add_free_level("bar_station")
		_check(not StationManager.has_pending_choice(), "level 3's pick is asked once")
	PerkManager.owned_ids.assign(owned_before)

	_check(PerkManager.offers_after_day(3) and not PerkManager.offers_after_day(2) and not PerkManager.offers_after_day(ScoreProgression.RUN_LENGTH_ROUNDS), "event Days but the last offer perks")
	var texts_ok := true
	for perk_id: String in EventPerks.IDS:
		texts_ok = texts_ok and PerkManager.title(perk_id) != perk_id and PerkManager.description(perk_id) != ""
	_check(texts_ok, "every event perk has a name and text")
	PerkManager.roll_offer()
	var all_event := PerkManager.offer_ids.size() == PerkManager.OFFER_SIZE
	for perk_id: String in PerkManager.offer_ids:
		all_event = all_event and EventPerks.is_event_perk(perk_id)
	_check(all_event, "the reward screen offers %d event perks" % PerkManager.OFFER_SIZE)

	# Tip Jar: Gold at once.
	var gold := EconomyManager.amount
	PerkManager.offer_ids.assign([EventPerks.GOLD])
	PerkManager.pick(0)
	_check(PerkManager.has(EventPerks.GOLD) and EconomyManager.amount == gold + EventPerks.GOLD_GAIN and PerkManager.pending_choice().is_empty(), "Tip Jar pays %d Gold" % EventPerks.GOLD_GAIN)
	EconomyManager.remove(EventPerks.GOLD_GAIN)
	PerkManager.owned_ids.assign(owned_before)

	# Menu Cut asks for a kind; a kind that would take the deck under its minimum can't be chosen.
	PerkManager.offer_ids.assign([EventPerks.CULL_KIND])
	PerkManager.pick(0)
	var kinds := PerkManager.choice_options(EventPerks.CULL_KIND)
	_check(PerkManager.pending_choice() == EventPerks.CULL_KIND and not kinds.is_empty(), "Menu Cut asks for an Ingredient kind (%d offered)" % kinds.size())
	PerkManager.skip_choice()
	_check(PerkManager.pending_choice().is_empty(), "a choice can be given up")
	PerkManager.owned_ids.assign(owned_before)

	# The deck-card perks reach the board's cards too (the pick comes before the Night), never its Meals.
	var reach_board := get_tree().get_first_node_in_group("board_group") as Board
	var board_card: TileCard = null
	var meal_on_board: TileCard = null
	var board_cards := 0
	if reach_board != null:
		for cell: BoardCell in reach_board.get_all_cells_with_cards():
			if cell.active_tile_card is MealCard:
				meal_on_board = cell.active_tile_card
				continue
			board_cards += 1
			if board_card == null:
				board_card = cell.active_tile_card
	var reach := PerkManager.reach_cards()
	_check(board_card != null and reach.has(board_card) and not reach.has(meal_on_board)
		and PerkManager.reach_size() == DeckManager.deck_size() + board_cards,
		"the deck-card perks reach the board's cards but not its Meals")
	if board_card != null and board_card.can_upgrade():
		_check(PerkManager.upgradable_cards().has(board_card), "Sharpen Up can pick a board card")

	# Hand size perks.
	var draw := DeckManager.hour_draw()
	var discards := DeckManager.discards_per_day()
	PerkManager.owned_ids.append(EventPerks.BIG_HAND)
	_check(DeckManager.hour_draw() == draw + 1 and DeckManager.discards_per_day() == discards - 1, "Full Hands draws one more and discards one fewer")
	PerkManager.owned_ids.assign(owned_before)
	PerkManager.owned_ids.append(EventPerks.HELD_HAND)
	_check(PerkManager.keeps_hand() and DeckManager.hour_draw() <= EventPerks.HELD_HAND_LIMIT, "Mise en Place keeps the hand within its limit")
	PerkManager.owned_ids.assign(owned_before)

	# Front Counter: the first two Stations gain a regular spot; the Meal slots keep their coords.
	var map := get_tree().get_first_node_in_group("board_group") as Board
	_check(map != null, "the board is found for the extra spot check")
	if map != null:
		var size_0 := map.get_segment_size(0)
		var size_2 := map.get_segment_size(2)
		var meal_slots := map.get_meal_slot_coords(0)
		PerkManager.owned_ids.append(EventPerks.FRONT_SLOTS)
		PerkManager.board_slots_changed.emit()
		_check(map.get_segment_size(0) == size_0 + 1 and map.get_segment_size(1) == size_0 + 1 and map.get_segment_size(2) == size_2, "Front Counter adds a spot to the first two Stations")
		_check(map.get_meal_slot_coords(0) == meal_slots and not map.is_meal_slot(map.get_first_tile_coords_in_segment(0)), "the extra spot is a regular one and the Meal slots stay put")
		PerkManager.owned_ids.assign(owned_before)
		PerkManager.board_slots_changed.emit()
		_check(map.get_segment_size(0) == size_0, "an extra spot no longer owned goes away")
	PerkManager.owned_ids.assign(owned_before)
	PerkManager.offer_ids.clear()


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


## Plays the first hand card with a legal spot. meal: true plays only a Meal, false only a deck card,
## null either.
func _play_one(hand: Hand, meal: Variant = null, segment: int = -1) -> bool:
	var map := get_tree().get_first_node_in_group("board_group") as Board
	# Empty spots first: a play onto a placed card would replace it (TileCard.REPLACE_ENABLED).
	var cells := map.get_cells_in_trigger_order()
	cells.sort_custom(func(a: BoardCell, b: BoardCell) -> bool: return a.active_tile_card == null and b.active_tile_card != null)
	for card_ui: CardUI in _hand_cards(hand):
		var card := card_ui.card as TileCard
		if meal != null and (card is MealCard) != bool(meal):
			continue
		for cell: BoardCell in cells:
			if segment >= 0 and map.get_segment_index(cell.coordinates) != segment:
				continue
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


func _hand_meal_ids() -> Array[String]:
	var ids: Array[String] = []
	for card: TileCard in DeckManager.hand:
		if card is MealCard:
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
