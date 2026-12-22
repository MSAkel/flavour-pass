extends RefCounted

## Decisions for one playtest bot. The runner owns the real day flow and calls these at the
## same points a player decides. Every method may await. Defaults do the least a player can.

## Bot id written to the report.
var id := "base"
## PlaytestRunner driving the run. Exposes map, sim, hand, legal_cells(), and the action helpers.
var runner: Node


func on_run_started() -> void:
	pass


## Extra facts about this bot's run for the report (details.bot_profile).
func describe() -> Dictionary:
	return {}


## Decision state that changes during play, so --extra-hours can roll the bot back with the run.
func capture_state() -> Dictionary:
	return {}


func restore_state(_state: Dictionary) -> void:
	pass


## Start of a day, before the first Hour. Technique can be rearranged here.
func on_day_started() -> void:
	pass


## Index of the card to take, -1 to spend a reroll, or runner.SKIP_PICK (-2) to skip the pick.
## A picked card goes on top of the draw pile, so it is in the next Hour's hand.
func choose_offer(_offer: Array[TileCard], _is_reward: bool) -> int:
	return 0


## {"card": TileCard, "cell": BoardCell} to play, {"discard": true} to throw the hand away and draw a new
## one (DeckManager.discard_hand, no play used), or {"end": true} to end the Hour with plays left.
func choose_hand_action(hand: Array[TileCard]) -> Dictionary:
	for card: TileCard in hand:
		var cells: Array[BoardCell] = runner.legal_cells(card)
		if not cells.is_empty():
			return {"card": card, "cell": cells[0]}
	return {"end": true}


## Belt drinks before the Hour resolves. Call runner.drink_condiment().
func before_resolve() -> void:
	pass


## One merchant visit. visit is a playtest_merchant_visit.gd (PlaytestRunner.MERCHANT_VISIT).
func shop(_visit: RefCounted) -> void:
	pass


## Prep: today's Meal offer. Returns the offer index to take, or -1 to skip. Default: the first
## Meal offered (Day 1 lists the chef's signature Meals first). Untuned placeholder.
func choose_meal_offer(offer_ids: Array[String]) -> int:
	return _simple_meal_offer(offer_ids)


## The simple version (the default; novices use it until they discover the decision).
func _simple_meal_offer(offer_ids: Array[String]) -> int:
	return 0 if not offer_ids.is_empty() else -1


## Prep: places owned Meals on the board (MealManager.place). Default: every Meal not on the board
## goes on the first open Meal slot, top Station first. Untuned placeholder.
func place_meals() -> void:
	_simple_meal_placement()


## The simple version (the default; novices use it until they discover the decision).
func _simple_meal_placement() -> void:
	for meal_id: String in MealManager.unplaced_ids():
		for cell: BoardCell in runner.map.get_cells_in_trigger_order():
			if cell.active_tile_card == null and MealManager.can_place(runner.map, meal_id, cell):
				MealManager.place(runner.map, meal_id, cell)
				break


## Prep: a Station type id per row ("" for none), asked before the Meals are placed and again after
## the Prep plays. Default: the type whose setup the row's regular cards meet (2 points), home to the
## row's Meals (1 point each) and to the Meals still to place (half a point each); no type, home to
## any Meal, when it scores more than every type (a tie goes to the type, which can level); the row
## keeps its type when nothing scores. Untuned placeholder.
func choose_station_types() -> Array[String]:
	return _simple_station_types()


## The simple version (the default; novices use it until they discover the decision).
func _simple_station_types() -> Array[String]:
	var picks: Array[String] = []
	var map: Board = runner.map
	for seg in map.get_segment_count():
		var cards: Array[TileCard] = map.get_regular_tile_cards(seg)
		var best := StationManager.get_station_type_id(seg)
		var best_score := 0.0
		for station_type: StationType in StationManager.get_station_types():
			var score := 2.0 if station_type.is_satisfied_by(cards) else 0.0
			score += meal_home_score(seg, station_type, 1.0, 0.5)
			if score > best_score:
				best_score = score
				best = station_type.id
		if untyped_home_score(seg, picks, 1.0, 0.5) > best_score:
			best = ""
		picks.append(best)
	return picks


## meal_home_score for a row with no type, home to every Meal: on_row for each Meal on the row,
## unplaced for each Meal still to place that fits its free Meal slots. picks holds the types already
## picked for the rows above: Meals that fit their untyped rows aren't counted again.
func untyped_home_score(seg: int, picks: Array[String], on_row: float, unplaced: float) -> float:
	var waiting := MealManager.unplaced_ids().size()
	for above in picks.size():
		if picks[above].is_empty():
			waiting -= _untyped_free_slots(above)
	return on_row * float(StationManager.meal_cells(seg).size()) \
		+ unplaced * float(clampi(waiting, 0, _untyped_free_slots(seg)))


## Free Meal slots on a row once it has no type: a difficulty-locked second slot is shut (level 1).
func _untyped_free_slots(seg: int) -> int:
	var count := 0
	var slots: Array[Vector2i] = runner.map.get_meal_slot_coords(seg)
	for index in slots.size():
		if index > 0 and StationManager.has_meal_slot_lock(seg):
			continue
		var cell := runner.map.map_data.get(slots[index]) as BoardCell
		if cell != null and cell.active_tile_card == null:
			count += 1
	return count


## How much a type suits a row's Meals: on_row for each Meal on the row it is home to, unplaced for
## each owned Meal not on the board it is home to (Meals go only on their home Stations).
func meal_home_score(seg: int, station_type: StationType, on_row: float, unplaced: float) -> float:
	var score := 0.0
	for cell: BoardCell in StationManager.meal_cells(seg):
		if station_type.is_home_to(cell.active_tile_card as MealCard):
			score += on_row
	for meal_id: String in MealManager.unplaced_ids():
		if station_type.is_home_to(MealManager.template_for(meal_id)):
			score += unplaced
	return score


## A Station type's level 3 or 6 pick (perk ids, PerkManager). Called mid-Hour, so it must not await.
## Default: the first option. Untuned placeholder.
func choose_station_perk(_perk_ids: Array[String]) -> int:
	return 0


## The Night: rows whose type takes each free level, in order, each row at most
## StationManager.FREE_LEVELS_PER_STATION_PER_NIGHT times (NightManager refuses more). Default: the
## rows whose setup is met, top first, one level each. Untuned placeholder.
func choose_free_levels(count: int) -> Array[int]:
	return _simple_free_levels(count)


## The simple version (the default; novices use it until they discover the decision). Skips rows in
## exclude (already picked).
func _simple_free_levels(count: int, exclude: Array[int] = []) -> Array[int]:
	var rows: Array[int] = []
	for seg in runner.map.get_segment_count():
		if StationManager.is_setup_met(seg) and not exclude.has(seg):
			rows.append(seg)
	for seg in runner.map.get_segment_count():
		if StationManager.get_station_type(seg) != null and not exclude.has(seg) and not rows.has(seg):
			rows.append(seg)
	var picks: Array[int] = []
	for seg: int in rows:
		if picks.size() >= count:
			break
		picks.append(seg)
	return picks


## The reward screen after an event Day: the offered event perk (EventPerks) to keep (index), -1 for
## none. Default: the first. Untuned placeholder.
func choose_perk(offer_ids: Array[String]) -> int:
	return 0 if not offer_ids.is_empty() else -1


## A kept event perk's choice (PerkManager.choice_options, only the ones PerkManager.can_choose
## allows). Default: Station levels for the highest-level type on the board; for a kind to destroy,
## one no board card is, else the first. Untuned.
func choose_event_perk_option(perk_id: String, options: Array[String]) -> String:
	if options.is_empty():
		return ""
	if perk_id == EventPerks.STATION_LEVELS:
		var best := options[0]
		var best_level := -1
		for seg in runner.map.get_segment_count():
			var type_id := StationManager.get_station_type_id(seg)
			if type_id in options and StationManager.get_type_level(type_id) > best_level:
				best = type_id
				best_level = StationManager.get_type_level(type_id)
		return best
	if perk_id == EventPerks.CULL_KIND:
		var on_board := {}
		for cell: BoardCell in runner.map.get_all_cells_with_cards():
			on_board[IngredientKindRules.rule_kind(cell.active_tile_card)] = true
		for option: String in options:
			if not on_board.has(StringName(option)):
				return option
	return options[0]


## Sharpen Up: the deck cards to upgrade (EventPerks.UPGRADE_PICKS at most). Default: Kitchenware
## first, then by id. Untuned.
func choose_event_upgrades(cards: Array[TileCard]) -> Array[TileCard]:
	var sorted := cards.duplicate()
	sorted.sort_custom(func(a: TileCard, b: TileCard) -> bool:
		if a.type != b.type:
			return a.type == TileCard.TileCardType.KITCHENWARE
		return a.id < b.id
	)
	return sorted.slice(0, EventPerks.UPGRADE_PICKS)


## The Night: board spots to lock (NightManager.lock_limit() at most). Locked cards stay on the
## board for the next Day; the rest go back to the deck. Default: upgraded cards first,
## then the top Stations' cards (they cook first), in trigger order. Untuned.
func choose_locks(limit: int) -> Array[Vector2i]:
	return _simple_locks(limit)


## The simple version (the default; novices use it until they discover the decision).
func _simple_locks(limit: int) -> Array[Vector2i]:
	var cells: Array[BoardCell] = []
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if NightManager.can_lock(cell):
			cells.append(cell)
	var order := {}
	for index in cells.size():
		order[cells[index]] = index
	cells.sort_custom(func(a: BoardCell, b: BoardCell) -> bool:
		if a.active_tile_card.is_upgraded() != b.active_tile_card.is_upgraded():
			return a.active_tile_card.is_upgraded()
		return int(order[a]) < int(order[b])
	)
	var locks: Array[Vector2i] = []
	for cell: BoardCell in cells.slice(0, limit):
		locks.append(cell.coordinates)
	return locks
