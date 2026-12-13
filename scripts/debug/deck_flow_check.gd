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
	await _check_prep_meals()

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
	var occupied: Array[BoardCell] = []
	for occupied_cell: BoardCell in map.get_all_cells_with_cards():
		# Lock Ingredients and Kitchenware here, so the Meal's return to the list is checked too.
		if not (occupied_cell.active_tile_card is MealCard):
			occupied.append(occupied_cell)
	_check(NightManager.lock_limit() == NightManager.START_LOCK_LIMIT, "Night 1 allows %d lock (got %d)" % [NightManager.START_LOCK_LIMIT, NightManager.lock_limit()])
	_check(occupied.size() >= 2, "the board holds cards at the Night")
	var locked_coords := Vector2i(-1, -1)
	var locked_id := ""
	if occupied.size() >= 2:
		locked_coords = occupied[0].coordinates
		locked_id = String(occupied[0].active_tile_card.id)
		_check(NightManager.toggle_lock(map, locked_coords), "a card can be locked at the Night")
		_check(not NightManager.toggle_lock(map, occupied[1].coordinates), "no lock past the limit")
		_check(NightManager.toggle_upgrade(map, occupied[1].coordinates), "an unlocked card can take the Night's upgrade")
	var upgraded_id := String(occupied[1].active_tile_card.id) if occupied.size() >= 2 else ""
	_check(NightManager.free_levels_left == StationManager.FREE_LEVELS_PER_NIGHT, "the Night has %d free levels" % StationManager.FREE_LEVELS_PER_NIGHT)
	var grill_level := StationManager.get_type_level("grilling_station")
	_check(NightManager.assign_free_level(0), "a free level goes to a typed Station")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1, "the free level raised the type's level")
	StationManager.set_station_type(1, "grilling_station")
	_check(StationManager.get_level(1) == grill_level + 1, "levels belong to the type, on any row")
	StationManager.set_station_type(1, "")
	var deck_before_clear := DeckManager.deck_size()
	await _confirm_night()
	_check(map.get_all_cells_with_cards().size() == 1, "the Night cleared every card but the locked one (%d left)" % map.get_all_cells_with_cards().size())
	_check(MealManager.owned_ids.size() == 1 and MealManager.unplaced_ids().size() == 1, "the Night took the Meal back to the owned Meals")
	var kept_cell := map.map_data.get(locked_coords) as BoardCell
	_check(kept_cell != null and kept_cell.active_tile_card != null and String(kept_cell.active_tile_card.id) == locked_id, "the locked card stayed on its spot")
	_check(DeckManager.deck_size() == deck_before_clear, "the clear kept every deck card")
	_check(upgraded_id.is_empty() or DeckManager.is_premium_id(upgraded_id), "the Night's upgrade turned %s premium" % upgraded_id)
	_check_stacking_to_premium(map)
	_check_perks(map)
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
	_check(MealManager.offer_ids.size() == MealManager.OFFER_SIZE and MealManager.can_pick(), "Day 2's Prep offers %d new Meals" % MealManager.offer_ids.size())
	_check(not MealManager.offer_ids.has(MealManager.owned_ids[0]) if not MealManager.owned_ids.is_empty() else true, "the offer leaves out owned Meals")
	var day_2_offer := MealManager.offer_ids.duplicate()
	var day_2_free := MealManager.free_rerolls_left

	# Save mid-Prep, leave, and Continue: the deck, hand and Prep must come back as they were.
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
	_check(MealManager.offer_ids == day_2_offer, "Continue kept today's Meal offer")
	_check(StationManager.get_type_level("grilling_station") == grill_level + 1 and StationManager.get_station_type_id(0) == "grilling_station", "Continue kept Station types and levels")
	_check(MealManager.free_rerolls_left == day_2_free and MealManager.owned_ids.size() == 1, "Continue kept the owned Meals and rerolls")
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


## Day 1's Prep Meals: an offer of OFFER_SIZE with the chef's signature Meals first, no Meal in the
## deck, a free reroll, the pick, placing it on a Meal slot (and back), selling refused nothing.
func _check_prep_meals() -> void:
	var map := get_tree().get_first_node_in_group("board_group") as Board
	_check(MealManager.owned_ids.is_empty(), "a run starts with no Meals")
	_check(MealManager.offer_ids.size() == MealManager.OFFER_SIZE, "Prep offers %d Meals" % MealManager.offer_ids.size())
	var signature := ChefRegistry.get_signature_meal_ids(GameManager.selected_chef)
	_check(signature.is_empty() or MealManager.offer_ids.slice(0, signature.size()) == signature, "Day 1's offer starts with the signature Meals")
	for card: TileCard in DeckManager.all_cards():
		if card is MealCard:
			_fail("Meal %s is in the deck" % card.id)
			return
	var gold := EconomyManager.amount
	_check(MealManager.reroll_price() == 0 and MealManager.reroll(), "the first reroll is free")
	_check(EconomyManager.amount == gold and MealManager.free_rerolls_left == MealManager.FREE_REROLLS - 1, "a free reroll costs nothing")
	_check(MealManager.pick_offer(0), "a Meal can be picked")
	_check(MealManager.owned_ids.size() == 1 and not MealManager.can_pick(), "one pick a Day")
	var meal_id := MealManager.owned_ids[0]
	var slot: BoardCell = null
	for cell: BoardCell in map.get_cells_in_trigger_order():
		if map.is_meal_slot(cell.coordinates) and MealManager.can_place(map, meal_id, cell):
			slot = cell
			break
	_check(slot != null, "an open Meal slot takes the Meal")
	if slot == null:
		return
	_check(MealManager.place(map, meal_id, slot), "the Meal is placed")
	_check(slot.active_tile_card is MealCard and MealManager.is_placed(meal_id), "the Meal sits on its slot")
	_check(MealManager.unplace(map, slot) and slot.active_tile_card == null, "a placed Meal goes back to the list")
	_check(MealManager.place(map, meal_id, slot), "the Meal is placed again")
	# Station types are set in Prep; cards never form or switch one.
	_check(StationManager.get_station_type(0) == null, "Day 1 rows start with no type")
	_check(StationManager.set_station_type(0, "grilling_station"), "Prep sets a row's type")
	_check(StationManager.get_station_type_id(0) == "grilling_station" and StationManager.get_level(0) == StationManager.START_LEVEL, "the new type starts at level 1")
	var rules := StationManager.family_rules_for(0)
	_check(rules.size() >= 1 and (rules[0] as FamilyRule).family == MealCard.Family.GRAIN, "Grain's rule works on every row")


## Stacking on hand-built cards: two duplicates take a card from 1 to 3 stars, which turns it premium
## (stars reset), and a premium card takes no more duplicates.
func _check_stacking_to_premium(map: Board) -> void:
	var cell: BoardCell = null
	for candidate: BoardCell in map.get_cells_in_trigger_order():
		if candidate.active_tile_card == null and not map.is_meal_slot(candidate.coordinates) and not candidate.is_placement_blocked():
			cell = candidate
			break
	var template: TileCard = null
	for card: TileCard in CardCatalog.get_draw_pool():
		if card.type == TileCard.TileCardType.INGREDIENT and not card.is_premium() and card.can_place_on_tile(cell):
			template = card
			break
	_check(cell != null and template != null, "a spot and an Ingredient for the stacking check")
	if cell == null or template == null:
		return
	DeckManager.make_deck_card(template).play_on(cell, false)
	DeckManager.make_deck_card(template).play_on(cell, false)
	_check(cell.active_tile_card.star_level == 2 and not cell.active_tile_card.is_premium(), "a duplicate adds a star")
	DeckManager.make_deck_card(template).play_on(cell, false)
	_check(cell.active_tile_card.is_premium() and cell.active_tile_card.star_level == 1, "3 stars turn the card premium")
	_check(not DeckManager.make_deck_card(template).can_play_on(cell), "no stacking onto a premium card")
	_check(is_equal_approx(cell.active_tile_card.star_output_scale(), TileCard.PREMIUM_INGREDIENT_SCALE), "a premium Ingredient scales its output")
	DeckManager.premium_ids.erase(template.id)
	cell.remove_tile_card()


## Perks: offered after event Days but the last, an offer of PerkManager.OFFER_SIZE, a pick, and
## All or Nothing turning a starred card premium or destroying it (and one deck copy).
func _check_perks(map: Board) -> void:
	_check(PerkManager.offers_after_day(3) and not PerkManager.offers_after_day(2) and not PerkManager.offers_after_day(12), "perks follow event Days, not the last Day")
	var owned_before := PerkManager.owned_ids.duplicate()
	PerkManager.roll_offer()
	_check(PerkManager.offer_ids.size() == PerkManager.OFFER_SIZE, "the reward screen offers %d perks" % PerkManager.OFFER_SIZE)
	var first := PerkManager.offer_ids[0] if not PerkManager.offer_ids.is_empty() else ""
	PerkManager.pick(0)
	_check(PerkManager.has(first) and PerkManager.offer_ids.is_empty(), "a perk can be kept")
	_check(PerkManager.title(first) != "" and PerkManager.description(first) != "", "a perk has a name and text")
	PerkManager.owned_ids.assign([PerkManager.ALL_OR_NOTHING])
	var cell: BoardCell = null
	for candidate: BoardCell in map.get_cells_in_trigger_order():
		if candidate.active_tile_card == null and not map.is_meal_slot(candidate.coordinates) and not candidate.is_placement_blocked():
			cell = candidate
			break
	var template: TileCard = null
	for card: TileCard in DeckManager.all_cards():
		if card.type == TileCard.TileCardType.INGREDIENT and not card.is_premium() and cell != null and card.can_place_on_tile(cell):
			template = card
			break
	if cell != null and template != null:
		var deck_size := DeckManager.deck_size()
		DeckManager.make_deck_card(template).play_on(cell, false)
		CondimentBoardEffects.star_up_placed_at(cell)
		var premium := cell.active_tile_card != null and cell.active_tile_card.is_premium()
		var destroyed := cell.active_tile_card == null and DeckManager.deck_size() == deck_size - 1
		_check(premium or destroyed, "All or Nothing turns a card premium or destroys it and a deck copy")
		DeckManager.premium_ids.erase(template.id)
		if cell.active_tile_card != null:
			cell.remove_tile_card()
		if destroyed:
			DeckManager.gain_card(template, DeckManager.Source.DEBUG)
			DeckManager.discard_pile.append_array(DeckManager.hand)
			DeckManager.hand.clear()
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
