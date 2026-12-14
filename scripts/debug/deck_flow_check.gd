extends Node

## Headless check of the deck rules on the real run screen (Hand, Day-end gold, Merchant, RoundFlow,
## saves), which the playtest bot skips. Fails on a broken rule or a script error.
##
## godot --headless --path . res://scenes/debug/deck_flow_check.tscn
##
## Plays Pitmaster on a fixed seed: Day 1 opens at Prep (the Meal offer overlay, the picked Meal
## comes to the hand and is played onto a Meal slot, then draw PREP_DRAW, play PREP_PLAYS, the rest
## is put away, no Discard), Start Service, then an Hour's plays end it (no pick between Hours), ends an
## Hour early with End Hour, saves, finishes the Day (the Night screen, then the summary leads to the
## Merchant, and the Day pays Gold per different Meal on the board), uses the removal service, checks
## the new Day's Prep reshuffled every pile, skips Day 2's offer, continues the saved run while the
## Meals are in the hand, ends the Meals with Done with Meals, then ends Day 2.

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
	_check(DeckManager.hand.is_empty() and not hand.can_end_hour(), "nothing is drawn and Start Service waits while the offer is open")
	await _check_prep_meals(hand, overlay)
	_check(DeckManager.deck_size() == deck_size, "the Meal joined no pile")
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW, "Prep hand holds %d cards" % DeckManager.hand.size())
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.PREP_DRAW and hand.can_end_hour(), "the Prep hand to be dealt")
	_check(not hand.can_discard_hand(), "no Discard in Prep")
	_check_station_types()

	# Prep: its plays put the rest of the hand away. Nothing cooks; Prep waits for Start Service.
	for _play in DeckManager.PREP_PLAYS:
		if not await _play_one(hand):
			return
	await _wait_until(func() -> bool: return DeckManager.hand.is_empty() and hand.is_hand_hidden(), "the Prep hand to be put away")
	_check(RoundFlow.is_in_prep(), "Prep stays open after its plays")
	_check(GameManager.remaining_turns == GameManager.get_max_turns_per_round(), "Prep used no Turn")
	_check(DeckManager.deck_size() == deck_size - DeckManager.PREP_PLAYS, "Prep's plays left the deck (a board card is the only copy)")
	_check(DeckManager.discard_pile.size() == DeckManager.PREP_DRAW - DeckManager.PREP_PLAYS, "Prep's unplayed cards were discarded")
	_check_prep_moves()
	RunSaveManager.save_current_run()
	var prep_payload: Dictionary = preload("res://scripts/helpers/save/atomic_save_file.gd").read_json_dictionary(RunSaveManager.save_path())
	_check(int((prep_payload.get("round_flow", {}) as Dictionary).get("step", -1)) == RoundFlow.Step.PREP, "a save in Prep records the Prep step")
	_check(hand.can_end_hour(), "Start Service is available in Prep")
	hand.end_hour()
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
	_check(not NightManager.pick_card(map, meal_coords), "a Meal opens no Lock button")
	_check(NightManager.lock_limit() == NightManager.START_LOCK_LIMIT, "Night 1 allows %d lock (got %d)" % [NightManager.START_LOCK_LIMIT, NightManager.lock_limit()])
	_check(occupied.size() >= 2, "the board holds cards at the Night")
	var locked_coords := Vector2i(-1, -1)
	var locked_id := ""
	if occupied.size() >= 2:
		locked_coords = occupied[0].coordinates
		locked_id = String(occupied[0].active_tile_card.id)
		_check(NightManager.toggle_lock(map, locked_coords), "a card can be locked at the Night")
		_check(not NightManager.toggle_lock(map, occupied[1].coordinates), "no lock past the limit")
	_check(NightManager.free_levels_left == StationManager.FREE_LEVELS_PER_NIGHT, "the Night has %d free levels" % StationManager.FREE_LEVELS_PER_NIGHT)
	var grill_level := StationManager.get_type_level("grilling_station")
	_check(NightManager.assign_free_level(0), "a free level goes to a typed Station")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1, "the free level raised the type's level")
	StationManager.set_station_type(1, "grilling_station")
	_check(StationManager.get_level(1) == grill_level + 1, "levels belong to the type, on any row")
	StationManager.set_station_type(1, "")
	var deck_before_clear := DeckManager.deck_size()
	var leaving := occupied.size() - (1 if locked_coords != Vector2i(-1, -1) else 0)
	await _confirm_night()
	_check(map.get_all_cells_with_cards().size() == 2, "the Night cleared every card but the locked one and the Meal (%d left)" % map.get_all_cells_with_cards().size())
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
	_check_perks()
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
	_check(RoundFlow.is_choosing_meal() and DeckManager.hand.is_empty(), "Day 2's Prep opens on the Meal offer")
	_check(map.get_all_cells_with_cards().size() == 2, "Day 2 starts with only the locked card and the Meal on the board")
	_check(MealManager.offer_ids.size() == MealManager.OFFER_SIZE and MealManager.can_pick(), "Day 2's Prep offers %d new Meals" % MealManager.offer_ids.size())
	_check(not MealManager.offer_ids.has(MealManager.owned_ids[0]) if not MealManager.owned_ids.is_empty() else true, "the offer leaves out owned Meals")
	var day_2_free := MealManager.free_rerolls_left
	# Take yesterday's Meal off the board, then skip the offer: the Meal comes back to the hand.
	_check(MealManager.unplace(map, map.map_data.get(meal_coords) as BoardCell), "a placed Meal can be taken off the board in Prep")
	_check(MealManager.unplaced_ids() == MealManager.owned_ids, "the Meal taken off stays owned")
	overlay = _find_meal_offer()
	overlay._on_skip_pressed()
	_check(not overlay.visible and RoundFlow.is_placing_meals(), "Skip closes the offer and the Meals come to the hand")
	_check(_hand_ids() == MealManager.owned_ids, "the hand holds the owned Meals")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == MealManager.owned_ids.size(), "the Meals to be dealt (%s shown)" % [_hand_ids_shown(hand)])

	# Save while the Meals are in the hand, leave, and Continue: the deck, hand and Prep come back.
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
	_check(RoundFlow.is_placing_meals(), "Continue resumed with the Meals to place")
	_check(MealManager.picked_today and MealManager.offer_ids.is_empty(), "Continue kept today's skipped offer")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1 and StationManager.get_station_type_id(0) == "grilling_station", "Continue kept Station types and levels")
	_check(MealManager.free_rerolls_left == day_2_free and MealManager.owned_ids.size() == 1, "Continue kept the owned Meals and rerolls")
	_check(_hand_ui_count(hand) == hand_before.size(), "the continued hand shows %d cards" % _hand_ui_count(hand))

	# End Day 2: the summary leads straight to the Merchant again.
	selection = get_tree().get_first_node_in_group("run_card_selection") as CardSelectionUI
	var deck_before_day_2_end := DeckManager.deck_size()
	# Done with Meals: the unplaced Meal leaves the hand (still owned) and Prep's cards are drawn.
	await _wait_until(func() -> bool: return hand.can_end_hour(), "Done with Meals to be available")
	hand.end_hour()
	_check(RoundFlow.get_prep_stage() == RoundFlow.PrepStage.CARDS, "Done with Meals moves on to Prep's cards")
	_check(DeckManager.hand.size() == DeckManager.PREP_DRAW, "Day 2 Prep hand holds %d cards" % DeckManager.hand.size())
	_check(MealManager.owned_ids.size() == 1 and MealManager.unplaced_ids().size() == 1, "the unplaced Meal stays owned")
	_check(DeckManager.deck_size() == deck_before_day_2_end, "the Meal left no card in the deck")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == DeckManager.PREP_DRAW and hand.can_end_hour(), "Start Service to be available")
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


## Day 1's Prep Meals: an offer of OFFER_SIZE with the chef's signature Meals first, no Meal in the
## deck, a free reroll, the pick on the overlay; the Meal comes to the hand, is played onto a Meal slot
## with no play used, and Prep's cards are drawn once the hand is empty.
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
	overlay._on_choice_selected(null, first_slot)
	_check(MealManager.owned_ids == [meal_id] and not MealManager.can_pick(), "one pick a Day")
	_check(not overlay.visible and RoundFlow.is_placing_meals(), "the pick closes the offer and the Meals come to the hand")
	_check(DeckManager.hand.size() == 1 and DeckManager.hand[0] is MealCard and DeckManager.hand[0].id == meal_id, "the hand holds the picked Meal")
	await _wait_until(func() -> bool: return _hand_ui_count(hand) == 1 and hand.can_end_hour(), "the Meal to be dealt")
	_check(DeckManager.plays_left() == 1, "the Meal can be played")
	if not await _play_one(hand):
		return
	_check(MealManager.is_placed(meal_id) and map.is_meal_slot(MealManager.placed_cell(map, meal_id).coordinates), "the Meal sits on a Meal slot")
	_check(DeckManager.plays_this_hour == 0, "placing the Meal used no play")
	await _wait_until(func() -> bool: return RoundFlow.get_prep_stage() == RoundFlow.PrepStage.CARDS, "Prep's cards once the Meals are placed")


## Station types are set in Prep; cards never form or switch one.
func _check_station_types() -> void:
	_check(StationManager.get_station_type(0) == null, "Day 1 rows start with no type")
	_check(StationManager.set_station_type(0, "grilling_station"), "Prep sets a row's type")
	_check(StationManager.get_station_type_id(0) == "grilling_station" and StationManager.get_level(0) == StationManager.START_LEVEL, "the new type starts at level 1")
	var rules := StationManager.family_rules_for(0)
	_check(rules.size() >= 1 and (rules[0] as FamilyRule).family == MealCard.Family.GRAIN, "Grain's rule works on every row")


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


## Replacing sends the old board card to the discard pile; Bin It destroys a board card for good.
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
	_check(second_card.get_overplay(cell) == TileCard.Overplay.REPLACE, "a different card replaces a placed one")
	second_card.play_on(cell, false)
	var old: TileCard = DeckManager.discard_pile.back() if not DeckManager.discard_pile.is_empty() else null
	_check(DeckManager.deck_size() == deck_size + 1 and old != null and old.id == first.id, "the replaced card went to the discard pile")
	if old != null:
		DeckManager.discard_pile.erase(old)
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


## Perks: offered after event Days but the last, an offer of PerkManager.OFFER_SIZE and a pick.
func _check_perks() -> void:
	_check(PerkManager.offers_after_day(3) and not PerkManager.offers_after_day(2) and not PerkManager.offers_after_day(12), "perks follow event Days, not the last Day")
	var owned_before := PerkManager.owned_ids.duplicate()
	PerkManager.roll_offer()
	_check(PerkManager.offer_ids.size() == PerkManager.OFFER_SIZE, "the reward screen offers %d perks" % PerkManager.OFFER_SIZE)
	var first := PerkManager.offer_ids[0] if not PerkManager.offer_ids.is_empty() else ""
	PerkManager.pick(0)
	_check(PerkManager.has(first) and PerkManager.offer_ids.is_empty(), "a perk can be kept")
	_check(PerkManager.title(first) != "" and PerkManager.description(first) != "", "a perk has a name and text")
	PerkManager.owned_ids.assign(owned_before)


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
	# Empty spots first: a play onto a placed card would replace it (TileCard.REPLACE_ENABLED).
	var cells := map.get_cells_in_trigger_order()
	cells.sort_custom(func(a: BoardCell, b: BoardCell) -> bool: return a.active_tile_card == null and b.active_tile_card != null)
	for card_ui: CardUI in _hand_cards(hand):
		var card := card_ui.card as TileCard
		for cell: BoardCell in cells:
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
