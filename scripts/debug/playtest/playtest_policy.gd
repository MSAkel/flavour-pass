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


## Index into StationManager.get_type_options for a type choice. 0 keeps the current type, or takes
## the first type offered (untuned).
func choose_station_type(_segment_index: int) -> int:
	return 0


## Prep: today's Meal offer. Returns the offer index to take, or -1 to skip. Default: the first
## Meal offered (Day 1 lists the chef's signature Meals first). Untuned placeholder.
func choose_meal_offer(offer_ids: Array[String]) -> int:
	return _simple_meal_offer(offer_ids)


## The simple version (the default; novices use it until they discover the decision).
func _simple_meal_offer(offer_ids: Array[String]) -> int:
	return 0 if not offer_ids.is_empty() else -1


## Prep: an owned Meal to sell before the offer (MealManager.sell), or "" for none. Default: none.
func choose_meal_sale() -> String:
	return ""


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


## Prep: a Station type id per row ("" for none), after the Prep plays. Default: the type whose setup
## the row's regular cards meet (2 points) and whose home families hold the row's Meals (1 point
## each, half for Fry); the row keeps its type when nothing scores. Untuned placeholder.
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
			for cell: BoardCell in map.get_cells_in_segment(seg):
				var meal := cell.active_tile_card as MealCard
				if meal != null and int(meal.family) in station_type.home_families:
					score += station_type.family_strength
			if score > best_score:
				best_score = score
				best = station_type.id
		picks.append(best)
	return picks


## The Night: rows whose type takes each free level, in order. Default: the rows whose setup is met,
## top first, one level each, then the top typed row again. Untuned placeholder.
func choose_free_levels(count: int) -> Array[int]:
	return _simple_free_levels(count)


## The simple version (the default; novices use it until they discover the decision).
func _simple_free_levels(count: int) -> Array[int]:
	var rows: Array[int] = []
	for seg in runner.map.get_segment_count():
		if StationManager.is_setup_met(seg):
			rows.append(seg)
	if rows.is_empty():
		for seg in runner.map.get_segment_count():
			if StationManager.get_station_type(seg) != null:
				rows.append(seg)
	var picks: Array[int] = []
	while not rows.is_empty() and picks.size() < count:
		picks.append(rows[picks.size() % rows.size()])
	return picks


## The reward screen after an event Day: the offered perk to keep (index), -1 for none. Default: a
## Station perk for a type on the board, else the first. Untuned placeholder.
func choose_perk(offer_ids: Array[String]) -> int:
	for i in offer_ids.size():
		var type_id := PerkManager.station_type_of(offer_ids[i])
		if type_id.is_empty():
			continue
		for seg in runner.map.get_segment_count():
			if StationManager.get_station_type_id(seg) == type_id:
				return i
	return 0 if not offer_ids.is_empty() else -1


## The Night: board spots to lock (NightManager.lock_limit() at most). Locked cards stay on the
## board for the next Day; the rest go back to the deck. Default: the cards with the most stars,
## then the top Stations' cards (they cook first), in trigger order. Untuned.
func choose_locks(limit: int) -> Array[Vector2i]:
	return _simple_locks(limit)


## The simple version (the default; novices use it until they discover the decision).
func _simple_locks(limit: int) -> Array[Vector2i]:
	var cells: Array[BoardCell] = []
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if cell.active_tile_card != null:
			cells.append(cell)
	var order := {}
	for index in cells.size():
		order[cells[index]] = index
	cells.sort_custom(func(a: BoardCell, b: BoardCell) -> bool:
		if a.active_tile_card.star_level != b.active_tile_card.star_level:
			return a.active_tile_card.star_level > b.active_tile_card.star_level
		return int(order[a]) < int(order[b])
	)
	var locks: Array[Vector2i] = []
	for cell: BoardCell in cells.slice(0, limit):
		locks.append(cell.coordinates)
	return locks


## The Night: the board spot whose card turns premium, or NightManager.NO_UPGRADE. Default: the
## regular card with the most stars, then the first in trigger order. Untuned placeholder.
func choose_upgrade() -> Vector2i:
	return _simple_upgrade()


## The simple version (the default; novices use it until they discover the decision).
func _simple_upgrade() -> Vector2i:
	var best: BoardCell = null
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if not NightManager.can_upgrade(cell):
			continue
		if best == null or cell.active_tile_card.star_level > best.active_tile_card.star_level:
			best = cell
	return best.coordinates if best != null else NightManager.NO_UPGRADE


## Level 3 station pick. Called mid-Hour, so it must not await.
func choose_station_perk(_segment_index: int) -> int:
	return 0
