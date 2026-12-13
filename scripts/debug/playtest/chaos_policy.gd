extends "res://scripts/debug/playtest/playtest_policy.gd"

## Bug hunter. Takes random legal actions, favouring Kitchenware and Meals because their
## retriggers and recipes stress the resolver most. Every roll comes from a seeded stream.

var _step := 0


func _init() -> void:
	id = "chaos"


func on_run_started() -> void:
	_step = 0


func _rng() -> RandomNumberGenerator:
	_step += 1
	return RunRng.create_rng("chaos:%d" % _step)


func _stress_weight(card: TileCard) -> float:
	match card.type:
		TileCard.TileCardType.KITCHENWARE:
			return 70.0
		TileCard.TileCardType.MEAL:
			return 55.0
	return 12.0


func _weighted_index(cards: Array[TileCard]) -> int:
	var weights: Array[float] = []
	var total := 0.0
	for card: TileCard in cards:
		var weight := _stress_weight(card) + _rng().randf() * 8.0
		weights.append(weight)
		total += weight
	var roll := _rng().randf() * total
	for index in cards.size():
		roll -= weights[index]
		if roll <= 0.0:
			return index
	return cards.size() - 1


func choose_offer(offer: Array[TileCard], _is_reward: bool) -> int:
	if EconomyManager.can_reroll() and _rng().randf() < 0.2:
		return -1
	if _rng().randf() < 0.1:
		return runner.SKIP_PICK
	return _weighted_index(offer)


func choose_hand_action(hand: Array[TileCard]) -> Dictionary:
	if DeckManager.can_discard_hand() and _rng().randf() < 0.1:
		return {"discard": true}
	var card: TileCard = hand[_weighted_index(hand)]
	var cells: Array[BoardCell] = runner.legal_cells(card)
	if cells.is_empty() or _rng().randf() < 0.1:
		return {"end": true}
	return {"card": card, "cell": cells[_rng().randi_range(0, cells.size() - 1)]}


## Random Meal offer choices: reroll now and then, sometimes sell an owned Meal, pick at random or
## skip.
func choose_meal_offer(offer_ids: Array[String]) -> int:
	while MealManager.can_reroll() and _rng().randf() < 0.25:
		MealManager.reroll()
	offer_ids = MealManager.offer_ids
	if not MealManager.owned_ids.is_empty() and _rng().randf() < 0.1:
		MealManager.sell(MealManager.owned_ids[_rng().randi_range(0, MealManager.owned_ids.size() - 1)])
	if offer_ids.is_empty() or _rng().randf() < 0.1:
		return -1
	return _rng().randi_range(0, offer_ids.size() - 1)


## Random Meal placement: random owned Meals on random Meal slots, with moves and swaps and returns.
func place_meals() -> void:
	var slots: Array[BoardCell] = []
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if runner.map.is_meal_slot(cell.coordinates):
			slots.append(cell)
	if slots.is_empty() or MealManager.owned_ids.is_empty():
		return
	for _attempt in _rng().randi_range(0, 12):
		var meal_id: String = MealManager.owned_ids[_rng().randi_range(0, MealManager.owned_ids.size() - 1)]
		var cell: BoardCell = slots[_rng().randi_range(0, slots.size() - 1)]
		if MealManager.placed_cell(runner.map, meal_id) == cell:
			MealManager.unplace(runner.map, cell)
		else:
			MealManager.place(runner.map, meal_id, cell)


## Random upgrade, or none now and then.
func choose_upgrade() -> Vector2i:
	var options: Array[Vector2i] = []
	for cell: BoardCell in runner.map.get_all_cells_with_cards():
		if NightManager.can_upgrade(cell):
			options.append(cell.coordinates)
	if options.is_empty() or _rng().randf() < 0.15:
		return NightManager.NO_UPGRADE
	return options[_rng().randi_range(0, options.size() - 1)]


## Random Station types, or none, per row.
func choose_station_types() -> Array[String]:
	var ids: Array[String] = [""]
	for station_type: StationType in StationManager.get_station_types():
		ids.append(station_type.id)
	var picks: Array[String] = []
	for _seg in runner.map.get_segment_count():
		picks.append(ids[_rng().randi_range(0, ids.size() - 1)])
	return picks


## Random rows for the free levels, sometimes fewer than offered.
func choose_free_levels(count: int) -> Array[int]:
	var picks: Array[int] = []
	for _i in _rng().randi_range(0, count):
		picks.append(_rng().randi_range(0, runner.map.get_segment_count() - 1))
	return picks


## A random perk, or none now and then.
func choose_perk(offer_ids: Array[String]) -> int:
	if offer_ids.is_empty() or _rng().randf() < 0.1:
		return -1
	return _rng().randi_range(0, offer_ids.size() - 1)


## Random locks: any number up to the limit, on random occupied spots.
func choose_locks(limit: int) -> Array[Vector2i]:
	var occupied: Array[Vector2i] = []
	for cell: BoardCell in runner.map.get_all_cells_with_cards():
		occupied.append(cell.coordinates)
	RunRng.shuffle_with(_rng(), occupied)
	return occupied.slice(0, _rng().randi_range(0, mini(limit, occupied.size())))


func before_resolve() -> void:
	if not runner.use_condiments:
		return
	for slot in CondimentManager.BELT_SIZE + 1:
		var condiment: Condiment = CondimentManager.get_slot(slot)
		if condiment == null or _rng().randf() > 0.4:
			continue
		var occupied: Array[BoardCell] = []
		for cell: BoardCell in runner.map.get_cells_in_trigger_order():
			if cell.active_tile_card != null:
				occupied.append(cell)
		if condiment.needs_tile_target() and occupied.is_empty():
			continue
		var a: BoardCell = null
		var b: BoardCell = null
		if condiment.needs_tile_target():
			a = occupied[_rng().randi_range(0, occupied.size() - 1)]
			b = occupied[_rng().randi_range(0, occupied.size() - 1)]
		runner.drink_condiment(slot, a, b)


func on_day_started() -> void:
	var from_slot := _rng().randi_range(0, TechniqueManager.SLOT_COUNT - 1)
	var to_slot := _rng().randi_range(0, TechniqueManager.SLOT_COUNT - 1)
	if TechniqueManager.get_technique(from_slot) != null and from_slot != to_slot:
		runner.move_technique(from_slot, to_slot)


func shop(visit: RefCounted) -> void:
	for _attempt in 4:
		var choice := _rng().randi_range(0, 3)
		match choice:
			0:
				# A shelf can roll no tile cards at all (every slot a Technique).
				if not visit.cards.is_empty():
					var index := _rng().randi_range(0, visit.cards.size() - 1)
					if visit.cards[index] != null and EconomyManager.can_afford(visit.price_of(visit.cards[index])):
						visit.buy_card(index)
			1:
				if not visit.technique.is_empty():
					var index := _rng().randi_range(0, visit.technique.size() - 1)
					if visit.technique[index] != null:
						if not TechniqueManager.has_free_slot():
							runner.sell_technique(_rng().randi_range(0, TechniqueManager.SLOT_COUNT - 1))
						if EconomyManager.can_afford(visit.price_of(visit.technique[index])):
							visit.buy_technique(index, TechniqueManager.first_free_slot())
			2:
				if runner.use_condiments and CondimentManager.can_add():
					var index := _rng().randi_range(0, visit.condiments.size() - 1)
					if visit.condiments[index] != null and EconomyManager.can_afford(visit.price_of(visit.condiments[index])):
						visit.buy_condiment(index)
			3:
				if not visit.packs.is_empty():
					var index := _rng().randi_range(0, visit.packs.size() - 1)
					var contents: Array[Card] = visit.open_pack(index)
					# Sometimes take nothing, as a player can.
					if not contents.is_empty() and _rng().randf() < 0.85:
						var kept: Card = contents[_rng().randi_range(0, contents.size() - 1)]
						visit.keep_from_pack(kept, TechniqueManager.first_free_slot())
	if runner.use_condiments and _rng().randf() < 0.3:
		visit.buy_bin_it()
	# Now and then use the removal service on a random deck card.
	if _rng().randf() < 0.3 and DeckManager.can_remove_card():
		var deck := DeckManager.all_cards()
		visit.remove_deck_card(deck[_rng().randi_range(0, deck.size() - 1)])
	if EconomyManager.can_afford(visit.next_reroll_cost()) and _rng().randf() < 0.3:
		visit.reroll()


func choose_station_type(segment_index: int) -> int:
	return _rng().randi_range(0, maxi(0, StationManager.get_type_options(segment_index).size() - 1))


func choose_station_perk(segment_index: int) -> int:
	var options := StationManager.get_choice_options(segment_index)
	return _rng().randi_range(0, maxi(0, options.size() - 1))
