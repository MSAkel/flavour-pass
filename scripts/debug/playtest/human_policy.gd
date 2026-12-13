extends "res://scripts/debug/playtest/human_policy_valuation.gd"

## Plays like a careful player who previews each option before committing.
## Every play, pick, buy, technique move and drink is tried as a what-if Hour with the real resolver
## (PlaytestSim). Card text, technique, station perks and the chef speciality all count because the game
## runs them, so there is no card table to keep in sync with balance changes.
##
## Values are in run-score units: the change in one Hour's score times the Hours left in the run.
## Gold converts through what a merchant card is worth right now, so it fades as the run ends.
## Tuning, state, valuation, placement and Meal plans live in human_policy_valuation.gd.

## What _best_shop_item picked to buy.
enum ShopPick { CARD, TECHNIQUE, CONDIMENT, PACK }


## A shelf item _best_shop_item picked: its kind and index on the shelf. A Technique also has the
## seat it goes to and the seat sold first (-1: none).
class ShopChoice:
	var kind: ShopPick
	var index: int
	var slot: int = -1
	var sell_slot: int = -1

	func _init(p_kind: ShopPick, p_index: int, p_slot: int = -1, p_sell_slot: int = -1) -> void:
		kind = p_kind
		index = p_index
		slot = p_slot
		sell_slot = p_sell_slot


func _init() -> void:
	id = "human"


func on_run_started() -> void:
	var chef_id := GameManager.selected_chef.id if GameManager.selected_chef != null else ""
	_profile = CHEF_PROFILES.get(chef_id, DEFAULT_PROFILE)
	_market = 0.0
	_baselines.clear()
	_contributions.clear()


func capture_state() -> Dictionary:
	var baselines: Array = []
	for baseline: Dictionary in _baselines:
		baselines.append(baseline.duplicate())
	return {
		"baseline": _baseline.duplicate(),
		"baselines": baselines,
		"contributions": _contributions.duplicate(),
		"market": _market,
	}


func restore_state(state: Dictionary) -> void:
	_baseline = (state["baseline"] as Dictionary).duplicate()
	_baselines.clear()
	for baseline: Dictionary in state.get("baselines", []):
		_baselines.append(baseline.duplicate())
	_contributions = (state.get("contributions", {}) as Dictionary).duplicate()
	_market = float(state["market"])


#region Decisions

func choose_offer(offer: Array[TileCard], is_reward: bool) -> int:
	await _refresh_baseline()
	var best_index := 0
	var best_value := -INF
	for index in offer.size():
		var card := offer[index]
		var placement := await _best_placement(card)
		var value := 0.0
		if placement["cell"] != null:
			value = maxf(value, float(placement["value"]))
		if value > 0.0:
			value *= _pick_bias(card)
		if value > best_value:
			best_value = value
			best_index = index
	_note_market(best_value)
	if _should_reroll(best_value, is_reward):
		return -1
	# A weak card only thins the deck's draws, so pass on it once the deck is big enough.
	if best_value <= 0.0 or (DeckManager.deck_size() >= SKIP_DECK_SIZE and best_value < _market * SKIP_BELOW_MARKET):
		return runner.SKIP_PICK
	return best_index


func _should_reroll(best_value: float, is_reward: bool) -> bool:
	if not EconomyManager.can_reroll() or _market <= 0.0:
		return false
	if best_value >= _market * REROLL_BELOW_MARKET:
		return false
	# Picks only come at the end of the Day, so free rerolls are always worth using.
	var cost := EconomyManager.get_reroll_cost()
	if cost == 0:
		return true
	# A paid reroll's price climbs for the rest of the run: pay only for a weak offer,
	# and keep enough Gold for the Merchant.
	return is_reward and best_value < _market * PAID_REROLL_BELOW_MARKET \
		and EconomyManager.amount - cost >= int(_profile["shop_reserve"]) + TileCard.SHOP_PRICE


func choose_hand_action(hand: Array[TileCard]) -> Dictionary:
	await _refresh_baseline()
	var best: Dictionary = {}
	var best_value := -INF
	var best_long_value := 0.0
	var nets: Array[float] = []
	for card: TileCard in hand:
		var placement := await _best_placement(card)
		var value := float(placement["net"]) if placement["cell"] != null else -INF
		nets.append(maxf(0.0, value))
		if placement["cell"] != null and value > best_value:
			best_value = value
			best_long_value = float(placement["value"]) - float(placement["urgency"])
			best = {"card": card, "cell": placement["cell"]}
	# With no card picks the hand is where the bot sees cards, so it keeps the yardstick current.
	_note_market(best_long_value)
	# A weak hand: throw it away for a new one while the Day has discards (no play used), else end
	# the Hour when nothing is worth a spot, since unplayed cards are only discarded. Untuned.
	var weak := best.is_empty() or best_value <= 0.0 or best_value < _market * DISCARD_BELOW_MARKET
	if _may_discard() and DeckManager.can_discard_hand():
		if weak:
			return {"discard": true}
		# Searching: a new hand is worth a few ordinary cards plus the better odds of drawing what
		# the Day's Meal plans still lack; keep the hand when its best plays are worth more.
		nets.sort()
		nets.reverse()
		var keep := 0.0
		for i in mini(DeckManager.plays_left(), nets.size()):
			keep += nets[i]
		var search := float(DeckManager.plays_left()) * _market * DISCARD_FILLER_SHARE
		search += await _discard_plan_gain()
		if search > keep:
			_log_search_discard()
			return {"discard": true}
	if best.is_empty() or best_value <= 0.0:
		return {"end": true}
	return best


## Counts discards taken to search for plan cards (details.search_discards).
func _log_search_discard() -> void:
	runner.note_search_discard()


func choose_station_perk(segment_index: int) -> int:
	var options := StationManager.get_choice_options(segment_index)
	var best_index := 0
	var best_value := -INF
	for index in options.size():
		var perk := options[index]
		var value := 0.0
		for cell: BoardCell in runner.map.get_cells_in_segment(segment_index):
			var card := cell.active_tile_card
			if card == null or not perk.matches(card):
				continue
			value += (perk.output_scale - 1.0) * _contribution(cell)
			value += float(perk.flat_flavour) * float(_baseline_for(segment_index)["mult"])
		if value > best_value:
			best_value = value
			best_index = index
	return best_index

#endregion

#region Fresh board (Prep, Night, perks)

## Prep: the offered Meal whose best Meal plan on today's board is worth most (what-if Hours with its
## recipe complete, x the odds of drawing the rest). -1 skips when none is worth a slot.
func choose_meal_offer(offer_ids: Array[String]) -> int:
	await _refresh_baseline()
	var best_index := -1
	var best_value := 0.0
	for index in offer_ids.size():
		var value := await _meal_value(offer_ids[index])
		if value > best_value:
			best_value = value
			best_index = index
	# A Meal costs nothing to hold: with room to spare, take the best even at no value.
	if best_index < 0 and not offer_ids.is_empty() and MealManager.owned_ids.size() < MEAL_SLOTS_WORTH_FILLING:
		best_index = 0
	return best_index


## Prep: the owned Meal to sell before the offer, or "" for none. With the list full, the weakest
## Meal goes when it is worth less than MEAL_SELL_BELOW of the best one on offer. Untuned.
func choose_meal_sale() -> String:
	if MealManager.owned_ids.size() < MealManager.MAX_OWNED or MealManager.offer_ids.is_empty():
		return ""
	await _refresh_baseline()
	var best_offer := 0.0
	for meal_id: String in MealManager.offer_ids:
		best_offer = maxf(best_offer, await _meal_value(meal_id))
	var weakest := ""
	var weakest_value := INF
	for meal_id: String in MealManager.owned_ids:
		var value := await _meal_value(meal_id)
		if value < weakest_value:
			weakest_value = value
			weakest = meal_id
	return weakest if weakest_value < best_offer * MEAL_SELL_BELOW else ""


## Prep: places owned Meals one at a time, each on the free Meal slot where its plan is worth most
## (with a bonus where the row's type is home to its family). Rows left over take the rest.
func place_meals() -> void:
	await _refresh_baseline()
	# "<meal id>|<segment>" -> value; only the row that just took a Meal is valued again.
	var values := {}
	while true:
		var best_id := ""
		var best_cell: BoardCell = null
		var best_value := -INF
		for meal_id: String in MealManager.unplaced_ids():
			var meal := MealManager.template_for(meal_id)
			for segment in _segment_count():
				var slot := _free_meal_slot(meal, segment)
				if slot == null or not MealManager.can_place(runner.map, meal_id, slot):
					continue
				var key := "%s|%d" % [meal_id, segment]
				if not values.has(key):
					values[key] = await _plan_bonus(meal, slot) + _family_fit(meal, segment)
				if float(values[key]) > best_value:
					best_value = float(values[key])
					best_id = meal_id
					best_cell = slot
		if best_cell == null or not MealManager.place(runner.map, best_id, best_cell):
			break
		var placed_segment: int = runner.map.get_segment_index(best_cell.coordinates)
		for key: String in values.keys():
			if key.ends_with("|%d" % placed_segment):
				values.erase(key)
		_forget_plans(placed_segment)


## A Meal's best plan on any free Meal slot of today's board.
func _meal_value(meal_id: String) -> float:
	var meal := MealManager.template_for(meal_id)
	if meal == null:
		return 0.0
	var best := 0.0
	for segment in _segment_count():
		var slot := _free_meal_slot(meal, segment)
		if slot != null:
			best = maxf(best, await _plan_bonus(meal, slot) + _family_fit(meal, segment))
	return best


## Bonus for a Meal on a row whose type is home to its family (the family rule works there).
func _family_fit(meal: MealCard, segment: int) -> float:
	var station_type := StationManager.get_station_type(segment)
	if station_type == null or not (int(meal.family) in station_type.home_families):
		return 0.0
	return _market * FAMILY_FIT_SHARE * station_type.family_strength


## Prep, after the Prep plays: each row's type, by how close its cards are to the setup, how many
## of its Meals the type is home to, the type's level, rows already given the type (they compete for
## its setup cards) and perks owned for it. Untuned weights.
func choose_station_types() -> Array[String]:
	var picks: Array[String] = []
	var map: Board = runner.map
	for seg in map.get_segment_count():
		var cards: Array[TileCard] = map.get_regular_tile_cards(seg)
		var best := StationManager.get_station_type_id(seg)
		var best_score := -INF
		for station_type: StationType in StationManager.get_station_types():
			var score := TYPE_SETUP_WEIGHT * (1.0 - float(_type_missing(station_type, cards)) / float(maxi(1, _setup_size(station_type))))
			for cell: BoardCell in map.get_cells_in_segment(seg):
				var meal := cell.active_tile_card as MealCard
				if meal != null and int(meal.family) in station_type.home_families:
					score += TYPE_FAMILY_WEIGHT * station_type.family_strength
			score += TYPE_LEVEL_WEIGHT * float(StationManager.get_type_level(station_type.id) - 1)
			score += TYPE_SHARED_WEIGHT * float(picks.count(station_type.id))
			score += TYPE_PERK_WEIGHT * float(PerkManager.station_perks_for_type(station_type.id).size())
			if score > best_score:
				best_score = score
				best = station_type.id
		picks.append(best)
	return picks


func _setup_size(station_type: StationType) -> int:
	return _type_missing(station_type, [] as Array[TileCard])


## The Night: free levels go, one at a time, to the type whose extra level adds most to tonight's
## board (a what-if Hour on every row). Falls back to the placeholder when no level adds anything.
func choose_free_levels(count: int) -> Array[int]:
	var picks: Array[int] = []
	await _refresh_baseline()
	for i in count:
		var best_seg := -1
		var best_value := 0.0
		var seen: Array[String] = []
		for seg in runner.map.get_segment_count():
			var type_id := StationManager.get_station_type_id(seg)
			if type_id.is_empty() or type_id in seen:
				continue
			seen.append(type_id)
			var value := await _evaluate(func() -> void: StationManager.add_free_level(type_id))
			if value > best_value:
				best_value = value
				best_seg = seg
		if best_seg < 0:
			var fallback: Array[int] = _simple_free_levels(count - i)
			picks.append_array(fallback)
			break
		picks.append(best_seg)
	return picks


## The reward screen: a Station perk counts for each row of its type (a level 6 perk more than a
## level 3 one); Double Batch and All or Nothing get flat weights. Untuned.
func choose_perk(offer_ids: Array[String]) -> int:
	var best_index := -1
	var best_value := -INF
	for index in offer_ids.size():
		var perk_id := offer_ids[index]
		var value := 0.0
		match perk_id:
			PerkManager.DOUBLE_BATCH:
				value = PERK_DOUBLE_BATCH_WEIGHT
			PerkManager.ALL_OR_NOTHING:
				value = PERK_ALL_OR_NOTHING_WEIGHT
			_:
				var type_id := PerkManager.station_type_of(perk_id)
				var rows := 0
				for seg in runner.map.get_segment_count():
					if StationManager.get_station_type_id(seg) == type_id:
						rows += 1
				var weight := PERK_CAPSTONE_WEIGHT if perk_id.contains(":%s:" % PerkManager.CAPSTONE_TAG) else 1.0
				value = float(rows) * weight
		if value > best_value:
			best_value = value
			best_index = index
	return best_index


## The Night: locks the cards worth most tomorrow: what each added today, raised for its stars
## (they are kept only on a locked card) and for a row whose setup is met. Meals come back anyway.
func choose_locks(limit: int) -> Array[Vector2i]:
	await _refresh_baseline()
	var cells: Array[BoardCell] = []
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if cell.active_tile_card != null and not (cell.active_tile_card is MealCard):
			cells.append(cell)
	var values := {}
	for cell: BoardCell in cells:
		var card := cell.active_tile_card
		var value := maxf(_contribution(cell), 1.0) * (1.0 + LOCK_STAR_WEIGHT * float(card.star_level))
		if StationManager.is_setup_met(runner.map.get_segment_index(cell.coordinates)):
			value *= LOCK_SETUP_FACTOR
		values[cell] = value
	cells.sort_custom(func(a: BoardCell, b: BoardCell) -> bool: return float(values[a]) > float(values[b]))
	var locks: Array[Vector2i] = []
	for cell: BoardCell in cells.slice(0, limit):
		locks.append(cell.coordinates)
	return locks


## The Night: the card whose premium version adds most to its row (a what-if Hour), turned premium
## for the rest of the run.
func choose_upgrade() -> Vector2i:
	await _refresh_baseline()
	var best: BoardCell = null
	var best_value := 0.0
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if not NightManager.can_upgrade(cell):
			continue
		var card_id := cell.active_tile_card.id
		var seg: int = runner.map.get_segment_index(cell.coordinates)
		var result: Dictionary = await runner.sim.evaluate(func() -> void: DeckManager.make_premium(card_id), seg)
		var value := float(int(result["score"]) - int(_baseline_for(seg)["score"]))
		if value > best_value:
			best_value = value
			best = cell
	if best == null:
		return _simple_upgrade()
	return best.coordinates

#endregion

#region Technique

func on_day_started() -> void:
	await _refresh_baseline()
	# Technique act for the station in their slot. Try each seated technique member in every other slot.
	var best_move := Vector2i(-1, -1)
	var best_value := 0.0
	for from_slot in TechniqueManager.SLOT_COUNT:
		if TechniqueManager.get_technique(from_slot) == null:
			continue
		for to_slot in TechniqueManager.SLOT_COUNT:
			if to_slot == from_slot:
				continue
			if to_slot < from_slot and TechniqueManager.get_technique(to_slot) != null:
				continue
			var value := await _evaluate(func() -> void: TechniqueManager.move_technique(from_slot, to_slot))
			if value > best_value:
				best_value = value
				best_move = Vector2i(from_slot, to_slot)
	if best_move.x >= 0 and best_value > _market * 0.05:
		runner.move_technique(best_move.x, best_move.y)


func _technique_value(technique: TechniqueCard, slot: int) -> float:
	var seat := func() -> void: TechniqueManager.add_technique_to_slot(technique, slot)
	return await _evaluate(seat) + _day_hook_value(seat)


func _seated_technique_value(slot: int) -> float:
	var remove := func() -> void: TechniqueManager.slots[slot] = null
	var hour_value := -await _evaluate(remove)
	return hour_value - _day_hook_value(remove)


## Gold and condiments the roster earns from start and end of day hooks, with change applied,
## over the days left. The Hour simulation cannot see these.
func _day_hook_value(change: Callable) -> float:
	var days_left := _merchants_left()
	if days_left <= 0:
		return 0.0
	var with_change := _measure_day_hooks(change)
	var without := _measure_day_hooks(func() -> void: pass)
	var gold := float(with_change["gold"] - without["gold"])
	var condiments := float(with_change["condiments"] - without["condiments"])
	return float(days_left) * (gold * _gold_value() + condiments * _one_shot_worth())


func _measure_day_hooks(change: Callable) -> Dictionary:
	var sim: RefCounted = runner.sim
	var saved: Dictionary = sim.snapshot()
	sim.is_simulating = true
	change.call()
	var gold_before := EconomyManager.amount
	var empty_before := CondimentManager.empty_slot_count()
	TechniqueManager.on_day_ended()
	TechniqueManager.on_day_started()
	var result := {
		"gold": EconomyManager.amount - gold_before,
		"condiments": empty_before - CondimentManager.empty_slot_count(),
	}
	sim.restore(saved)
	sim.is_simulating = false
	return result

#endregion

#region Merchant

func shop(visit: RefCounted) -> void:
	await _refresh_baseline()
	var reserve := int(_profile["shop_reserve"]) if _merchants_left() > 1 else 0
	await _use_removal_service(visit, reserve)
	var rerolls := 0
	while true:
		var card_values: Dictionary = {}
		while true:
			var best := await _best_shop_item(visit, reserve, card_values)
			if best == null:
				break
			var bought := false
			match best.kind:
				ShopPick.CARD:
					bought = visit.buy_card(best.index)
				ShopPick.TECHNIQUE:
					if best.sell_slot >= 0:
						runner.sell_technique(best.sell_slot)
					bought = visit.buy_technique(best.index, best.slot)
					await _refresh_baseline()
					card_values.clear()
				ShopPick.CONDIMENT:
					bought = visit.buy_condiment(best.index)
				ShopPick.PACK:
					bought = await _open_and_keep_pack(visit, best.index)
					# A kept Technique changes the roster, so every estimate is stale.
					await _refresh_baseline()
					card_values.clear()
			if not bought:
				break
		var spare: int = EconomyManager.amount - reserve - GOLD_COMFORT
		var reroll_budget := clampi(MIN_MERCHANT_REROLLS + spare / 10, MIN_MERCHANT_REROLLS, MAX_MERCHANT_REROLLS)
		if rerolls >= reroll_budget:
			break
		var after_reroll: int = EconomyManager.amount - visit.next_reroll_cost()
		if after_reroll < reserve + 2 * TileCard.SHOP_PRICE:
			break
		if not _may_reroll_shop():
			break
		visit.reroll()
		rerolls += 1
	_maybe_buy_bin_it(visit, reserve)


## Keeps one Bin It in hand when gold is spare (untuned).
func _maybe_buy_bin_it(visit: RefCounted, reserve: int) -> void:
	if not runner.use_condiments or CondimentManager.bin_it_count > 0:
		return
	if EconomyManager.amount - reserve - GOLD_COMFORT < int(visit.bin_it_price()):
		return
	visit.buy_bin_it()


## Takes the weakest deck cards out while the deck is big and gold allows. The weakest card is the
## one whose best play now is worth least.
func _use_removal_service(visit: RefCounted, reserve: int) -> void:
	for _removal in MAX_REMOVALS_PER_VISIT:
		if DeckManager.deck_size() <= REMOVAL_DECK_TARGET or not DeckManager.can_remove_card():
			return
		if EconomyManager.amount - DeckManager.removal_price() < reserve + TileCard.SHOP_PRICE:
			return
		var weakest: TileCard = null
		var weakest_value := INF
		for card: TileCard in _removal_candidates():
			var placement := await _best_placement(card)
			var value := float(placement["net"]) if placement["cell"] != null else -INF
			if value < weakest_value:
				weakest_value = value
				weakest = card
		if weakest == null or weakest_value >= _market * REMOVE_BELOW_MARKET:
			return
		if not visit.remove_deck_card(weakest):
			return


## One deck card per id, those with no copy on the board first (a copy there can still merge),
## at most REMOVAL_CANDIDATES of them so a visit stays cheap.
func _removal_candidates() -> Array[TileCard]:
	var on_board: Array[String] = []
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if cell.active_tile_card != null:
			on_board.append(String(cell.active_tile_card.id))
	var loose: Array[TileCard] = []
	var placed: Array[TileCard] = []
	var seen: Array[String] = []
	for card: TileCard in DeckManager.all_cards():
		if String(card.id) in seen:
			continue
		seen.append(String(card.id))
		if String(card.id) in on_board:
			placed.append(card)
		else:
			loose.append(card)
	loose.append_array(placed)
	return loose.slice(0, REMOVAL_CANDIDATES)


## Whether this bot thinks of rerolling the shelf. A subclass can say no.
func _may_reroll_shop() -> bool:
	return true


## Best affordable item by value per coin, among those worth their price.
## Null when nothing on the shelf is worth buying.
func _best_shop_item(visit: RefCounted, reserve: int, card_values: Dictionary) -> ShopChoice:
	var best: ShopChoice = null
	var best_ratio := 0.0
	var spendable: int = EconomyManager.amount - reserve

	for index: int in visit.cards.size():
		var card: TileCard = visit.cards[index]
		if card == null or visit.price_of(card) > spendable:
			continue
		if not card_values.has(index):
			var placement := await _best_placement(card)
			var value := float(placement["value"]) if placement["cell"] != null else 0.0
			# Bought cards are shuffled into the deck, so they come up less often than a pick.
			value *= _deck_draw_share()
			card_values[index] = value * _pick_bias(card) if value > 0.0 else value
		var ratio := _buy_ratio(float(card_values[index]), visit.price_of(card))
		if ratio > best_ratio:
			best_ratio = ratio
			best = ShopChoice.new(ShopPick.CARD, index)

	for index: int in visit.technique.size():
		var technique: TechniqueCard = visit.technique[index]
		if technique == null:
			continue
		var choice := await _technique_purchase_choice(technique)
		if choice.is_empty():
			continue
		var cost: int = visit.price_of(technique) - int(choice["refund"])
		if cost > spendable:
			continue
		var ratio := _buy_ratio(float(choice["value"]), cost)
		if ratio > best_ratio:
			best_ratio = ratio
			best = ShopChoice.new(ShopPick.TECHNIQUE, index, int(choice["slot"]), int(choice["sell_slot"]))

	if runner.use_condiments and CondimentManager.can_add():
		for index: int in visit.condiments.size():
			var condiment: Condiment = visit.condiments[index]
			if condiment == null or visit.price_of(condiment) > spendable:
				continue
			var ratio := _buy_ratio(_condiment_value(condiment), visit.price_of(condiment))
			if ratio > best_ratio:
				best_ratio = ratio
				best = ShopChoice.new(ShopPick.CONDIMENT, index)

	for index: int in visit.packs.size():
		if not visit.can_open_pack(index) or visit.pack_price(index) > spendable:
			continue
		var pack_key := "pack%d" % index
		if not card_values.has(pack_key):
			card_values[pack_key] = await _pack_value(visit, index)
		var ratio := _buy_ratio(float(card_values[pack_key]), visit.pack_price(index))
		if ratio > best_ratio:
			best_ratio = ratio
			best = ShopChoice.new(ShopPick.PACK, index)
	return best


## What opening a pack is worth: the buyer keeps the best card, so the best of a preview draw.
## The preview is not the pack's real contents, so the bot buys on the odds like a player would.
func _pack_value(visit: RefCounted, index: int) -> float:
	var best_value := 0.0
	for card: Card in visit.preview_pack(index):
		var kept: Dictionary = await _kept_card_choice(card)
		best_value = maxf(best_value, float(kept["value"]))
	return best_value


## {"value", "slot"} for keeping this card from a pack. slot is the Technique seat, else -1.
func _kept_card_choice(card: Card) -> Dictionary:
	if card is TechniqueCard:
		var choice := await _technique_purchase_choice(card as TechniqueCard)
		if choice.is_empty():
			return {"value": 0.0, "slot": TechniqueManager.first_free_slot()}
		return {"value": float(choice["value"]), "slot": int(choice["slot"])}
	var tile_card := card as TileCard
	var placement := await _best_placement(tile_card)
	var value := 0.0
	if placement["cell"] != null:
		value = maxf(value, float(placement["value"])) * _deck_draw_share()
	if value > 0.0:
		value *= _pick_bias(tile_card)
	return {"value": value, "slot": -1}


## Pays for a pack, then keeps the best card it really holds. False when it could not be opened.
func _open_and_keep_pack(visit: RefCounted, index: int) -> bool:
	var contents: Array[Card] = visit.open_pack(index)
	if contents.is_empty():
		return false
	var best_card: Card = contents[0]
	var best_value := -INF
	var best_slot := -1
	for card in contents:
		var kept: Dictionary = await _kept_card_choice(card)
		if float(kept["value"]) > best_value:
			best_value = float(kept["value"])
			best_card = card
			best_slot = int(kept["slot"])
	visit.keep_from_pack(best_card, best_slot)
	return true


## Value per coin, or 0 when the item is below the buy floor for its price.
## The floor drops as gold piles up, so a rich bot buys anything that helps.
func _buy_ratio(value: float, price: int) -> float:
	var cost := float(maxi(1, price))
	if value <= 0.0:
		return 0.0
	if value < BUY_FLOOR_SHARE * _market * cost / GOLD_UNIT_PRICE * _gold_scarcity():
		return 0.0
	return value / cost


## {"slot", "sell_slot", "refund", "value"} for the best seat, or empty when it does not help.
func _technique_purchase_choice(technique: TechniqueCard) -> Dictionary:
	var best: Dictionary = {}
	var best_value := 0.0
	var free_slots: Array[int] = []
	for slot in TechniqueManager.SLOT_COUNT:
		if TechniqueManager.get_technique(slot) == null:
			free_slots.append(slot)
	if not free_slots.is_empty():
		for slot: int in free_slots:
			var value := await _technique_value(technique, slot)
			if value > best_value:
				best_value = value
				best = {"slot": slot, "sell_slot": -1, "refund": 0, "value": value}
		return best
	# Full roster. Replace the weakest seat if the newcomer is worth more there.
	var weakest_slot := -1
	var weakest_value := INF
	for slot in TechniqueManager.SLOT_COUNT:
		var value := await _seated_technique_value(slot)
		if value < weakest_value:
			weakest_value = value
			weakest_slot = slot
	if weakest_slot < 0:
		return best
	# Measured against the current roster, so the seat's old value is already subtracted.
	var replace := func() -> void: TechniqueManager.add_technique_to_slot(technique, weakest_slot)
	var gain := await _evaluate(replace) + _day_hook_value(replace)
	if gain <= 0.0:
		return best
	return {
		"slot": weakest_slot,
		"sell_slot": weakest_slot,
		"refund": TechniqueManager.get_technique(weakest_slot).get_sell_value(),
		"value": gain,
	}


func _condiment_value(condiment: Condiment) -> float:
	match condiment.effect_type:
		Condiment.EffectType.GOLD_DROP:
			return condiment.effect_value * _gold_value()
		Condiment.EffectType.GOLD_PER_UNIQUE_MEAL:
			return condiment.effect_value * float(EconomyManager.count_unique_board_meals()) * _gold_value()
		Condiment.EffectType.CONDIMENT_PACK:
			return 3.0 * _one_shot_worth() * 0.8
		Condiment.EffectType.GARNISH, Condiment.EffectType.ECHO, \
		Condiment.EffectType.NEXT_TRIGGER_ENERGY, Condiment.EffectType.NEXT_TRIGGER_MULT:
			return _one_shot_worth()
		Condiment.EffectType.WARD:
			return _one_shot_worth() * 0.5
		Condiment.EffectType.MINT_SIP:
			return condiment.effect_value * MINT_SIP_TRIGGERS * 2.0 * _gold_value()
		Condiment.EffectType.STAR_UP, Condiment.EffectType.DUPLICATE_ORDER:
			return _market * 0.5
		Condiment.EffectType.SWAP_SPOTS, Condiment.EffectType.BIN_IT:
			return _market * 0.15
	return 0.0

#endregion

#region Condiments

func before_resolve() -> void:
	if not runner.use_condiments:
		return
	for _attempt in CondimentManager.BELT_SIZE:
		if not CondimentManager.can_drink_now():
			return
		await _refresh_baseline()
		var drank := false
		# The belt, then Bin It below it.
		for slot in CondimentManager.BELT_SIZE + 1:
			var condiment: Condiment = CondimentManager.get_slot(slot)
			if condiment != null and await _try_drink(slot, condiment):
				drank = true
				break
		if not drank:
			return


func _try_drink(slot: int, condiment: Condiment) -> bool:
	match condiment.effect_type:
		Condiment.EffectType.GOLD_DROP:
			return runner.drink_condiment(slot)
		Condiment.EffectType.GOLD_PER_UNIQUE_MEAL:
			if EconomyManager.count_unique_board_meals() <= 0:
				return false
			return runner.drink_condiment(slot)
		Condiment.EffectType.CONDIMENT_PACK:
			# Three new bottles need the whole belt.
			if CondimentManager.empty_slot_count() < CondimentManager.BELT_SIZE - 1:
				return false
			return runner.drink_condiment(slot)
		Condiment.EffectType.MINT_SIP:
			if _merchants_left() <= 0:
				return false
			return await _drink_on_best_target(slot)
		Condiment.EffectType.GARNISH, Condiment.EffectType.ECHO, \
		Condiment.EffectType.NEXT_TRIGGER_ENERGY, Condiment.EffectType.NEXT_TRIGGER_MULT:
			if not _should_spend_one_shot():
				return false
			return await _drink_on_best_target(slot)
		Condiment.EffectType.WARD:
			if CondimentManager.empty_slot_count() > 0:
				return false
			var top := _placed_by_contribution(true)
			if top.is_empty():
				return false
			return runner.drink_condiment(slot, top[0])
		Condiment.EffectType.SWAP_SPOTS:
			return await _drink_best_swap(slot)
		Condiment.EffectType.DUPLICATE_ORDER:
			var top := _placed_by_contribution(true)
			if top.is_empty() or not runner.board_has_room():
				return false
			return runner.drink_condiment(slot, top[0])
		Condiment.EffectType.STAR_UP:
			var starred := _placed_by_contribution(true)
			if starred.is_empty():
				return false
			return runner.drink_condiment(slot, starred[0])
		Condiment.EffectType.BIN_IT:
			# Bin It takes no belt slot: only bin a card to make room on a full board.
			if runner.board_has_room():
				return false
			var weakest := _weakest_card(false)
			return weakest != null and runner.drink_condiment(slot, weakest)
	return false


## One-shots are saved for a day that needs them, unless the belt is full or the run is ending.
func _should_spend_one_shot() -> bool:
	return (
		_shortfall() > 0.0
		or CondimentManager.empty_slot_count() == 0
		or GameManager.current_round >= ScoreProgression.RUN_LENGTH_ROUNDS
	)


func _drink_on_best_target(slot: int) -> bool:
	var best_cell: BoardCell = null
	var best_value := 0.0
	# A drink lasts one Hour and only the cooking Station scores in it, so only its cards are targets.
	var cooking := _cooking_segment()
	var targets: Array[BoardCell] = []
	for cell: BoardCell in _placed_by_contribution(false):
		if _segment_of(cell) == cooking:
			targets.append(cell)
	for index in mini(DRINK_TARGETS, targets.size()):
		var cell: BoardCell = targets[index]
		var result: Dictionary = await runner.sim.evaluate(
			func() -> void: CondimentManager.headless_use_slot(slot, cell)
		)
		# A drink lasts one Hour, so it is not multiplied by the Hours left.
		var score_delta := float(int(result["score"]) - int(_baseline["score"]))
		var gold_delta := float(int(result["gold"]) - int(_baseline["gold"]))
		var value := score_delta + gold_delta * _gold_value() + _urgency(score_delta)
		if value > best_value:
			best_value = value
			best_cell = cell
	if best_cell == null:
		return false
	return runner.drink_condiment(slot, best_cell)


func _drink_best_swap(slot: int) -> bool:
	var cards := _placed_by_contribution(false)
	cards.resize(mini(SWAP_CANDIDATES, cards.size()))
	var best_pair: Array[BoardCell] = []
	var best_value := _market * 0.3
	for i in cards.size():
		for j in range(i + 1, cards.size()):
			var a: BoardCell = cards[i]
			var b: BoardCell = cards[j]
			var value := await _evaluate(func() -> void: CondimentManager.headless_use_slot(slot, a, b))
			if value > best_value:
				best_value = value
				best_pair = [a, b]
	if best_pair.is_empty():
		return false
	return runner.drink_condiment(slot, best_pair[0], best_pair[1])


## Occupied cells, highest last-Hour contribution first. Producers only when asked.
func _placed_by_contribution(producers_only: bool) -> Array[BoardCell]:
	var cells: Array[BoardCell] = []
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		var card := cell.active_tile_card
		if card == null:
			continue
		if producers_only and not TileCard.is_producer_type(card.type):
			continue
		cells.append(cell)
	cells.sort_custom(func(a: BoardCell, b: BoardCell) -> bool:
		return _contribution(a) > _contribution(b)
	)
	return cells


func _weakest_card(producers_only: bool) -> BoardCell:
	var cells := _placed_by_contribution(producers_only)
	return cells[cells.size() - 1] if not cells.is_empty() else null

#endregion
