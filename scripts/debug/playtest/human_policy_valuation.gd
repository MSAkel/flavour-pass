extends "res://scripts/debug/playtest/playtest_policy.gd"

## The human bot's tuning, state, valuation, placement and Meal plans, split out of human_policy.gd.
## human_policy.gd extends this with the decisions (offers, hand, perks, Technique, Merchant,
## condiments); novice_policy.gd extends human_policy.gd.


## Steers drafting toward each speciality's future payoff. The simulation already applies the
## speciality itself, so these only cover what one Hour cannot show.
const CHEF_PROFILES := {
	"sous_chef": {
		## Every third Kitchenware trigger repeats, so each extra Kitchenware raises later repeats.
		"kitchenware_pick_bias": 1.25,
		"beverage_pick_bias": 1.0,
		"gold_weight": 1.0,
		"shop_reserve": 4,
	},
	"sommelier": {
		"kitchenware_pick_bias": 1.0,
		## Beverages pay double, so draft them before their recipe is on the board.
		"beverage_pick_bias": 1.6,
		"gold_weight": 1.0,
		"shop_reserve": 4,
	},
	"restaurateur": {
		"kitchenware_pick_bias": 1.0,
		"beverage_pick_bias": 1.0,
		## Builds from the shop (big starting purse, free reroll), so spend freely.
		"gold_weight": 0.7,
		"shop_reserve": 0,
	},
}
const DEFAULT_PROFILE := {
	"kitchenware_pick_bias": 1.0,
	"beverage_pick_bias": 1.0,
	"gold_weight": 1.0,
	"shop_reserve": 4,
}

## Reroll an offer whose best card is worth less than this share of a typical pick.
const REROLL_BELOW_MARKET := 0.55
## How quickly the typical-pick estimate follows new offers.
const MARKET_SMOOTHING := 0.3
## Candidate spots per station. The first and last empty spot cover order-sensitive effects.
const MAX_CELLES_PER_STATION := 2
## Weakest seated cards tried as replacement targets once a card has no empty spot left.
const MAX_REPLACE_CANDIDATES := 3
## Moving a base station one card closer to a type is worth this share of a typical pick.
const STATION_PROGRESS_SHARE := 0.15
## Fresh board: share of each later Day a placed card still counts for (the chance it is locked and
## kept). Untuned.
const BOARD_CARRY_SHARE := 0.1
## Fresh board decisions (human_policy.gd, "Fresh board" region). All untuned.
## Meals held before an offer worth nothing is skipped (the board has 8 Meal slots).
const MEAL_SLOTS_WORTH_FILLING := 8
## Station type scores: setup progress, each Meal the type is home to, each type level above 1,
## each other row already given the type (negative: the deck holds about 4 cards of a kind, so two rows
## of one type compete for its setup cards), each perk owned for the type. A row with no type can't
## take a Night level: it scores TYPE_NIGHT_LEVEL_WEIGHT less while Nights with a next Day are left.
const TYPE_SETUP_WEIGHT := 3.0
const TYPE_FAMILY_WEIGHT := 1.5
const TYPE_LEVEL_WEIGHT := 0.4
const TYPE_SHARED_WEIGHT := -1.5
const TYPE_PERK_WEIGHT := 1.0
const TYPE_NIGHT_LEVEL_WEIGHT := 0.4
## Locks: a row whose setup is met multiplies a card's lock value.
const LOCK_SETUP_FACTOR := 1.5
## Perk picks: a level 6 Station perk counts this many level 3 ones per row of its type.
const PERK_CAPSTONE_WEIGHT := 1.5
## The human bot's event perk order (EventPerks), best first. A guess, untuned.
const EVENT_PERK_PREFERENCE: Array[String] = [
	EventPerks.FRONT_SLOTS, EventPerks.BACK_SLOTS, EventPerks.STATION_LEVELS, EventPerks.SECOND_CHANCE,
	EventPerks.UPGRADE_TWO, EventPerks.LOCKS, EventPerks.BIG_HAND, EventPerks.UPGRADE_GAMBLE,
	EventPerks.GOLD, EventPerks.HELD_HAND, EventPerks.SMALL_HAND, EventPerks.MEAL_CHOICE,
	EventPerks.MEAL_REROLLS, EventPerks.CULL_KIND, EventPerks.MERCHANT_REROLLS, EventPerks.PACK_DISCOUNT,
]
## Meal plans (untuned). A plan is a Meal on a Station plus the cards its recipe still needs. Its
## worth = what the Station scores with the recipe complete (a what-if Hour) x the chance those
## cards are drawn and played before the Station cooks (from the deck the player can see) x the
## times it then cooks. A Meal or Ingredient that makes a plan likelier gets the difference, so the
## bot builds Stations that cook later instead of only feeding the one cooking now.
## Share of a plan's worth a placement is credited with: plays compete with other plans.
const PLAN_SHARE := 0.7
## Throw the hand away (Discard button) when its best play is worth less than this share of a
## typical pick and the Day has discards left (untuned).
const DISCARD_BELOW_MARKET := 0.35
## A card drawn at random is worth about this share of a typical pick: what a discard's new hand
## is worth before counting the plan cards it may find (untuned).
const DISCARD_FILLER_SHARE := 0.35
## Missing today's goal ends the run, so each point that closes the gap counts this many times over
## the run-long value (untuned). With one Station cooking per Turn, a card on a Station that has
## already cooked today scores only from tomorrow; this keeps a short Day's plays on the Stations
## still to cook.
const URGENCY_WEIGHT := 4.0
## A spot on a full board costs up to this share of a typical pick.
const SLOT_COST_SHARE := 0.25
## Cards tried as a target for a one-shot drink.
const DRINK_TARGETS := 5
## Cards considered for Swap Spots, all pairs among them.
const SWAP_CANDIDATES := 6
## Merchant rerolls per visit while gold is tight. Spare gold buys more looks at the shelf,
## which is also how the bot finds copies of its board cards to merge.
const MIN_MERCHANT_REROLLS := 3
const MAX_MERCHANT_REROLLS := 12
const GOLD_VALUE_SHARE := 0.5
## Gold a typical shelf card cost before the $1 card prices (untuned). The bot prices one coin from it,
## so cheaper cards do not triple what it thinks a coin is worth.
const GOLD_UNIT_PRICE := 3.0
## Gold up to about two visits of buying. Past this, each coin is worth less.
const GOLD_COMFORT := 12
## Buy a shelf item worth at least this share of a typical pick per merchant card price.
const BUY_FLOOR_SHARE := 0.3
## Estimated activations of one card in an Hour, for Mint Sip gold.
const MINT_SIP_TRIGGERS := 3.0
## Deck rules (untuned). Cards a Day draws, for how often a shuffled-in card comes up: 4 Hours of
## DeckManager.HOUR_DRAW, before any hand discards.
const DRAWS_PER_DAY := 20
## Skip a pick worth less than this share of a typical pick once the deck is this big.
const SKIP_BELOW_MARKET := 0.2
const SKIP_DECK_SIZE := 18
## Use the removal service on cards worth less than this share of a typical pick while the deck
## is above REMOVAL_DECK_TARGET. At most MAX_REMOVALS_PER_VISIT per visit.
const REMOVE_BELOW_MARKET := 0.1
const REMOVAL_DECK_TARGET := 18
const MAX_REMOVALS_PER_VISIT := 2
const REMOVAL_CANDIDATES := 8
## Pay for a card-pick reroll only when the best card is worth less than this share of a typical pick.
const PAID_REROLL_BELOW_MARKET := 0.3

var _profile: Dictionary = DEFAULT_PROFILE
## What-if result for the board as it stands, one per Station (segment index): only one Station
## cooks an Hour (Board.get_cooking_segment), so each is resolved on its own. Refreshed before
## each group of decisions.
var _baselines: Array[Dictionary] = []
## The cooking Station's baseline (this Hour's Station), for the one-Hour estimates.
var _baseline: Dictionary = {"score": 0, "gold": 0, "flavour": 0, "mult": 1.0}
## BoardCell coordinates -> score a placed card added the last time its Station was resolved.
var _contributions: Dictionary = {}
## Running value of the best card in an offer or hand, run-long value only (today's urgency left
## out, or Day 1's first hand would set the yardstick for gold and Meal bonuses at many times a
## card's real worth). The yardstick for gold and rerolls.
var _market := 0.0
## Urgency counted by _value_of since the last reset, so a placement can report its share.
var _urgency_seen := 0.0
## Meal plans for the board as it stands, built lazily per decision ("<segment>|<meal id>" -> plan).
var _plans: Dictionary = {}

#region Valuation

func _hours_left() -> int:
	var later_days := maxi(0, ScoreProgression.RUN_LENGTH_ROUNDS - GameManager.current_round)
	return maxi(1, GameManager.remaining_turns + later_days * GameManager.MAX_TURNS_PER_ROUND)


func _merchants_left() -> int:
	return maxi(0, ScoreProgression.RUN_LENGTH_ROUNDS - GameManager.current_round)


func _segment_count() -> int:
	return maxi(1, runner.map.get_segment_count())


## The Station this Hour cooks.
func _cooking_segment() -> int:
	return runner.map.get_cooking_segment_for_hour(GameManager.get_turn_number())


## True when the Station still cooks today: this Hour's Station or one a later Hour of the Day
## cooks. A Day that meets its goal early
## ends before the rest cook; the bot does not guess that.
func _cooks_today(segment: int) -> bool:
	var last_hour := GameManager.get_max_turns_per_round()
	for hour in range(GameManager.get_turn_number(), last_hour + 1):
		if runner.map.get_cooking_segment_for_hour(hour) == segment:
			return true
	return false


## Times the Station still cooks this run: today if it has not cooked yet, then once each later Day.
## board_card: the board resets each Day, so a placed card (or a Meal plan) pays today, plus
## BOARD_CARRY_SHARE of each later Day for the chance it is locked and kept.
func _cooks_left(segment: int, board_card := false) -> float:
	var later_days := maxi(0, ScoreProgression.RUN_LENGTH_ROUNDS - GameManager.current_round)
	var later := float(later_days) * (BOARD_CARRY_SHARE if board_card else 1.0)
	return later + (1.0 if _cooks_today(segment) else 0.0)


func _all_segments() -> Array[int]:
	var segments: Array[int] = []
	for segment in _segment_count():
		segments.append(segment)
	return segments


func _segment_of(cell: BoardCell) -> int:
	return runner.map.get_segment_index(cell.coordinates)


## Run-score value of one coin. Half of what a typical merchant card buys per coin,
## less as gold piles up past what a visit can spend.
func _gold_value() -> float:
	return (
		_market / GOLD_UNIT_PRICE * GOLD_VALUE_SHARE
		* float(_profile["gold_weight"]) * _gold_scarcity()
	)


## 1 while gold is tight, falling toward 0 as it piles up. Unspent gold at the end of the run
## is worth nothing, so a rich bot should buy anything that helps.
func _gold_scarcity() -> float:
	if _merchants_left() <= 0:
		return 0.0
	return clampf(float(GOLD_COMFORT) / float(maxi(1, EconomyManager.amount)), 0.0, 1.0)


## Resolves every Station as the board stands (one what-if Hour each) and notes what each placed
## card added.
func _refresh_baseline() -> void:
	_baselines.clear()
	_contributions.clear()
	_plans.clear()
	for segment in _segment_count():
		var produced: Dictionary = {}
		var read := func() -> void:
			for cell: BoardCell in runner.map.get_cells_in_segment(segment):
				var card := cell.active_tile_card
				if card != null:
					produced[cell.coordinates] = [float(card.hour_flavour_produced), float(card.hour_additive_mult_produced)]
		var result: Dictionary = await runner.sim.evaluate(func() -> void: pass, segment, read)
		_baselines.append(result)
		for coords: Vector2i in produced:
			var pair: Array = produced[coords]
			_contributions[coords] = float(pair[0]) * float(result["mult"]) + float(pair[1]) * float(result["flavour"])
	var current := clampi(_cooking_segment(), 0, _baselines.size() - 1)
	_baseline = _baselines[current]


func _baseline_for(segment: int) -> Dictionary:
	if segment < 0 or segment >= _baselines.size():
		return _baseline
	return _baselines[segment]


## Value of a change over the rest of the run. segments are the Stations it can touch (a placement:
## its own Station); empty means every Station (technique, swaps). Each is resolved as its own Hour and
## counted once for every time that Station still cooks.
## A change on given segments is a board change (a placement): it pays today, plus a small carry for
## the chance it is locked (_cooks_left).
func _evaluate(change: Callable, segments: Array[int] = []) -> float:
	var targets := segments if not segments.is_empty() else _all_segments()
	var total := 0.0
	for segment: int in targets:
		var result: Dictionary = await runner.sim.evaluate(change, segment)
		total += _value_of(result, segment, not segments.is_empty())
	return total


func _value_of(result: Dictionary, segment: int, board_card := false) -> float:
	var base := _baseline_for(segment)
	var score_delta := float(int(result["score"]) - int(base["score"]))
	var gold_delta := float(int(result["gold"]) - int(base["gold"]))
	var cooks := _cooks_left(segment, board_card)
	var urgency := _urgency(score_delta) if _cooks_today(segment) else 0.0
	_urgency_seen += urgency
	return score_delta * cooks + gold_delta * cooks * _gold_value() + urgency


## Score today still needs if every Station still to cook scores like its baseline.
func _shortfall() -> float:
	var projected := float(GameManager.total_round_score)
	for segment in _baselines.size():
		if _cooks_today(segment):
			projected += float(int(_baselines[segment]["score"]))
	return maxf(0.0, float(GameManager.required_score) - projected)


## Missing the goal ends the run, so closing today's gap outweighs long-term value.
func _urgency(score_delta: float) -> float:
	var shortfall := _shortfall()
	if shortfall <= 0.0 or score_delta <= 0.0:
		return 0.0
	var closes := minf(score_delta, shortfall)
	return closes * float(_hours_left()) * URGENCY_WEIGHT


func _note_market(value: float) -> void:
	if value <= 0.0:
		return
	_market = value if _market <= 0.0 else lerpf(_market, value, MARKET_SMOOTHING)


## Score the card on this cell added the last time its Station was resolved, from its own Flavour
## and Mult.
func _contribution(cell: BoardCell) -> float:
	return float(_contributions.get(cell.coordinates, 0.0))


func _one_shot_worth() -> float:
	# One Hour of a strong drink, counted again because it is saved for a day that needs it.
	# A typical Station's Hour, since a drink can be saved for whichever Station cooks.
	if _baselines.is_empty():
		return float(_baseline["score"]) * 1.5
	var total := 0.0
	for baseline: Dictionary in _baselines:
		total += float(int(baseline["score"]))
	return total / float(_baselines.size()) * 1.5


func _pick_bias(card: TileCard) -> float:
	var bias := 1.0
	if card.type == TileCard.TileCardType.KITCHENWARE:
		bias *= float(_profile["kitchenware_pick_bias"])
	if card.has_ingredient_tag(&"beverage"):
		bias *= float(_profile["beverage_pick_bias"])
	return bias

#endregion

#region Placement

## {"cell": best BoardCell or null, "value": float, "net": value less the board room it uses}
func _best_placement(card: TileCard) -> Dictionary:
	var best_cell: BoardCell = null
	var best_value := -INF
	var best_net := -INF
	var best_urgency := 0.0
	var slot_cost := _slot_cost()
	for cell: BoardCell in _candidate_cells(card):
		# Only an empty spot gives up board room. A merge or replacement's what-if already prices its cost.
		var cost := slot_cost if cell.active_tile_card == null else 0.0
		_urgency_seen = 0.0
		var value := await _evaluate(func() -> void: card.play_on(cell, false), [_segment_of(cell)] as Array[int])
		var urgency := _urgency_seen
		value += _station_progress_bonus(card, cell) + _unique_meal_gold(card)
		value += await _plan_bonus(card, cell)
		if value - cost > best_net:
			best_net = value - cost
			best_value = value
			best_cell = cell
			best_urgency = urgency
	return {"cell": best_cell, "value": best_value, "net": best_net, "urgency": best_urgency}


func _candidate_cells(card: TileCard) -> Array[BoardCell]:
	var empty: Array[BoardCell] = []
	var picked: Array[BoardCell] = []
	var replaceable: Array[BoardCell] = []
	for cell: BoardCell in runner.legal_cells(card):
		match card.get_overplay(cell):
			TileCard.Overplay.PLACE:
				empty.append(cell)
			TileCard.Overplay.MERGE:
				picked.append(cell)
			TileCard.Overplay.REPLACE:
				replaceable.append(cell)
	picked.append_array(_spread_by_station(empty))
	if empty.is_empty():
		replaceable.sort_custom(func(a: BoardCell, b: BoardCell) -> bool:
			return _contribution(a) < _contribution(b)
		)
		picked.append_array(replaceable.slice(0, MAX_REPLACE_CANDIDATES))
	return picked


func _spread_by_station(cells_in_order: Array[BoardCell]) -> Array[BoardCell]:
	var by_segment: Dictionary = {}
	for cell: BoardCell in cells_in_order:
		var segment_index: int = runner.map.get_segment_index(cell.coordinates)
		if not by_segment.has(segment_index):
			by_segment[segment_index] = [] as Array[BoardCell]
		by_segment[segment_index].append(cell)
	# Fresh board: a card on a Station that has already cooked today pays only if it is locked, so
	# those Stations are skipped while another still cooks.
	var cooking: Array = by_segment.keys().filter(func(segment_index: int) -> bool: return _cooks_today(segment_index))
	var segments: Array = cooking if not cooking.is_empty() else by_segment.keys()
	var picked: Array[BoardCell] = []
	for segment_index: int in segments:
		var cells: Array[BoardCell] = by_segment[segment_index]
		if cells.size() <= MAX_CELLES_PER_STATION:
			picked.append_array(cells)
		else:
			# A mostly empty Station: its spots differ only by neighbours, so try the one beside most cards.
			picked.append(_most_neighboured(cells))
	return picked


func _most_neighboured(cells: Array[BoardCell]) -> BoardCell:
	var best := cells[0]
	var best_count := -1
	for cell: BoardCell in cells:
		var count := 0
		for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var other := runner.map.map_data.get(cell.coordinates + offset) as BoardCell
			if other != null and other.active_tile_card != null:
				count += 1
		if count > best_count:
			best_count = count
			best = cell
	return best


#region Meal plans

## Plan bonus for placing card on cell: for a Meal, the worth of its plan on that Station; for an
## Ingredient or Kitchenware, how much likelier it makes the plans of the Station's waiting Meals
## and of the Meals in hand that could go there. A recipe it completes on the spot is left to the
## what-if Hour, which already serves the Meal.
func _plan_bonus(card: TileCard, cell: BoardCell) -> float:
	var segment := _segment_of(cell)
	var meal := card as MealCard
	if meal != null:
		if not runner.map.is_meal_slot(cell.coordinates) or meal.is_recipe_ready(cell):
			return 0.0
		var plan: Dictionary = await _plan_for(segment, meal, cell)
		# Every plan counts on the same draws, plays and discards: a new Meal is credited less for
		# each plan on the board still short of its recipe.
		return _plan_share() * _plan_ev(plan, _scenario_now(), []) / float(1 + _open_plan_count())
	if runner.map.is_meal_slot(cell.coordinates) or cell.active_tile_card != null:
		return 0.0
	var bonus := 0.0
	for plan: Dictionary in await _plans_on(segment):
		var before := _plan_ev(plan, _scenario_now(), [])
		var after := _plan_ev(plan, _scenario_now(), [card])
		bonus += maxf(0.0, after - before)
	return _plan_share() * bonus


## Meals on the board still short of their recipe.
## Drops the cached plans of one Station (its board changed).
func _forget_plans(segment: int) -> void:
	for key: String in _plans.keys():
		if key.begins_with("%d|" % segment):
			_plans.erase(key)


func _open_plan_count() -> int:
	var count := 0
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		var meal := cell.active_tile_card as MealCard
		if meal != null and not meal.is_recipe_ready(cell):
			count += 1
	return count


## Share of a plan's worth this player credits. A subclass that plans less can lower it.
func _plan_share() -> float:
	return PLAN_SHARE


## Plans a Station can hold: its own Meals still short of their recipe, and each Meal in hand that
## has a free Meal slot there.
func _plans_on(segment: int) -> Array[Dictionary]:
	var plans: Array[Dictionary] = []
	var seen: Dictionary = {}
	for meal_cell: BoardCell in runner.map.get_cells_in_segment(segment):
		var meal := meal_cell.active_tile_card as MealCard
		if meal != null and not meal.is_recipe_ready(meal_cell):
			seen[meal.id] = true
			plans.append(await _plan_for(segment, meal, meal_cell))
	for card: TileCard in DeckManager.hand:
		var meal := card as MealCard
		if meal == null or seen.has(meal.id):
			continue
		var slot := _free_meal_slot(meal, segment)
		if slot == null:
			continue
		seen[meal.id] = true
		plans.append(await _plan_for(segment, meal, slot))
	return plans


func _free_meal_slot(meal: MealCard, segment: int) -> BoardCell:
	for cell: BoardCell in runner.map.get_cells_in_segment(segment):
		if runner.map.is_meal_slot(cell.coordinates) and cell.active_tile_card == null and meal.can_play_on(cell):
			return cell
	return null


## {segment, meal_id, placed (Meal already on its slot), needs: Array of {"id"} or {"tag"},
## worth: score (and gold) the Station adds when it cooks with the recipe complete}. worth 0 when the
## Station has no room for the missing cards or nothing in the deck can fill them.
func _plan_for(segment: int, meal: MealCard, slot: BoardCell) -> Dictionary:
	var key := "%d|%s" % [segment, meal.id]
	if _plans.has(key):
		return _plans[key]
	var plan := {"segment": segment, "meal_id": meal.id, "placed": slot.active_tile_card != null,
		"needs": _recipe_needs(meal, segment), "worth": 0.0}
	var empty: Array[BoardCell] = []
	for cell: BoardCell in runner.map.get_cells_in_segment(segment):
		if not runner.map.is_meal_slot(cell.coordinates) and cell.active_tile_card == null and not cell.is_placement_blocked():
			empty.append(cell)
	var fillers := _filler_cards(plan["needs"])
	if fillers.size() == (plan["needs"] as Array).size() and fillers.size() <= empty.size():
		var placed: bool = plan["placed"]
		var change := func() -> void:
			if not placed:
				meal.play_on(slot, false)
			for index in fillers.size():
				fillers[index].play_on(empty[index], false)
		var result: Dictionary = await runner.sim.evaluate(change, segment)
		var base := _baseline_for(segment)
		plan["worth"] = maxf(0.0, float(int(result["score"]) - int(base["score"]))
			+ float(int(result["gold"]) - int(base["gold"])) * _gold_value())
	_plans[key] = plan
	return plan


## What the recipe still lacks on this Station, by printed cards: named cards first, then kinds.
## Kinds a Kitchenware lends are not counted on, so a plan never relies on a status.
func _recipe_needs(meal: MealCard, segment: int) -> Array[Dictionary]:
	var cards: Array[TileCard] = runner.map.get_regular_tile_cards(segment)
	var needs: Array[Dictionary] = []
	for card_id: String in meal.recipe_required_card_ids:
		if not cards.any(func(card: TileCard) -> bool: return card.id == card_id):
			needs.append({"id": card_id})
	var counts: Dictionary = meal.get_recipe_kind_counts()
	for tag: StringName in counts:
		var missing: int = meal._missing_for_tag(cards, tag)
		for i in missing:
			needs.append({"tag": tag})
	return needs


func _fills(card: TileCard, need: Dictionary) -> bool:
	if need.has("id"):
		return card.id == String(need["id"])
	var tag: StringName = need["tag"]
	return TileCard.matches_kind_filter(card, tag, false) or MealCard.wildcard_fills(card, tag, false)


## One deck card for each need (hand first, then the draw pile, then the discard pile), for the
## what-if that prices the complete recipe. Fewer than the needs when the deck can't fill them.
func _filler_cards(needs: Array) -> Array[TileCard]:
	var pool: Array[TileCard] = []
	pool.append_array(DeckManager.hand)
	pool.append_array(DeckManager.draw_pile)
	pool.append_array(DeckManager.discard_pile)
	var used: Dictionary = {}
	var picked: Array[TileCard] = []
	for need: Dictionary in needs:
		for card: TileCard in pool:
			if not used.has(card) and card.type != TileCard.TileCardType.MEAL and _fills(card, need):
				used[card] = true
				picked.append(card)
				break
	return picked


## Draws and plays the player still has, as one dictionary: the hand, the draw pile, plays left this
## Hour and the Day's hand discards. A discard what-if empties the hand and draws again.
func _scenario_now() -> Dictionary:
	return {
		"hand": DeckManager.hand.duplicate(),
		"pile": _drawable_today(DeckManager.draw_pile),
		"plays_left": DeckManager.plays_left(),
		# A player who doesn't use the Discard button yet gets no extra draws from it.
		"discards_left": DeckManager.discards_left if _may_discard() else 0,
		"extra_draws": 0,
	}


## The draw pile minus the cards Out of Stock keeps in it today.
func _drawable_today(pile: Array[TileCard]) -> Array[TileCard]:
	var drawable: Array[TileCard] = []
	for card: TileCard in pile:
		if not EventManager.is_card_out_of_stock(card):
			drawable.append(card)
	return drawable


func _scenario_after_discard() -> Dictionary:
	var scenario := _scenario_now()
	var hand_size: int = (scenario["hand"] as Array).size()
	scenario["hand"] = [] as Array[TileCard]
	scenario["discards_left"] = maxi(0, int(scenario["discards_left"]) - 1)
	scenario["extra_draws"] = hand_size
	return scenario


## Expected worth of a plan over the rest of the run. placed_now: cards assumed played this Hour
## (the card being valued), which fill needs for free (their play is already being spent).
func _plan_ev(plan: Dictionary, scenario: Dictionary, placed_now: Array) -> float:
	var worth := float(plan["worth"])
	if worth <= 0.0:
		return 0.0
	var segment: int = plan["segment"]
	var needs: Array = (plan["needs"] as Array).duplicate()
	for card: TileCard in placed_now:
		for i in needs.size():
			if _fills(card, needs[i]):
				needs.remove_at(i)
				break
	# Meals are placed in Prep from the owned list: placing one uses no play and needs no draw.
	var meal_play := 0
	var today := _cooks_today(segment)
	# The Meal goes back to the owned Meals at Night: a plan is mostly today's.
	var cooks := _cooks_left(segment, true)
	var p_today := 0.0
	if today:
		p_today = _p_complete_today(plan, needs, meal_play, segment, scenario, placed_now.size())
	var p_later := _p_complete_tomorrow(plan, needs, meal_play, segment)
	var later_cooks := maxf(0.0, cooks - (1.0 if today else 0.0))
	var ev := p_today * worth * cooks + (1.0 - p_today) * p_later * worth * later_cooks
	if today:
		ev += _urgency(p_today * worth)
	return ev


## Chance every need is drawn and played on this Station before it cooks today.
func _p_complete_today(plan: Dictionary, needs: Array, meal_play: int, segment: int, scenario: Dictionary, used_plays: int) -> float:
	var hours_after := segment + 1 - GameManager.get_turn_number()
	var plays := int(scenario["plays_left"]) - used_plays + hours_after * DeckManager.plays_per_hour()
	if meal_play > 0 and not _hand_has(scenario, String(plan["meal_id"])):
		return 0.0
	if needs.size() + meal_play > plays:
		return 0.0
	var draws := hours_after * DeckManager.HOUR_DRAW + int(scenario["extra_draws"]) \
		+ int(scenario["discards_left"]) * DeckManager.HOUR_DRAW / 2
	var pile: Array = scenario["pile"]
	var hand: Array = (scenario["hand"] as Array).duplicate()
	var chance := 1.0
	var taken: Dictionary = {}
	for need: Dictionary in needs:
		var in_hand := -1
		for i in hand.size():
			if _fills(hand[i], need):
				in_hand = i
				break
		if in_hand >= 0:
			hand.remove_at(in_hand)
			continue
		var copies := 0
		for card: TileCard in pile:
			if not taken.has(card) and _fills(card, need):
				copies += 1
		if copies == 0:
			return 0.0
		chance *= _p_drawn(copies, draws, pile.size())
		# Leave one copy for this need, so a second need of the same kind sees one fewer.
		for card: TileCard in pile:
			if not taken.has(card) and _fills(card, need):
				taken[card] = true
				break
	return chance


## Chance every need (and the Meal, if it isn't placed) turns up before the Station cooks on a
## later Day, from the whole reshuffled deck.
func _p_complete_tomorrow(plan: Dictionary, needs: Array, meal_play: int, segment: int) -> float:
	if _merchants_left() <= 0:
		return 0.0
	var hours := segment + 1
	if needs.size() + meal_play > hours * DeckManager.plays_per_hour():
		return 0.0
	var deck := DeckManager.all_cards()
	var discards := DeckManager.HAND_DISCARDS_PER_DAY if _may_discard() else 0
	var draws := hours * DeckManager.HOUR_DRAW + discards * DeckManager.HOUR_DRAW / 2
	var chance := 1.0
	var all_needs: Array = needs.duplicate()
	if meal_play > 0:
		all_needs.append({"id": plan["meal_id"]})
	var taken: Dictionary = {}
	for need: Dictionary in all_needs:
		var copies := 0
		for card: TileCard in deck:
			if not taken.has(card) and _fills(card, need):
				copies += 1
		if copies == 0:
			return 0.0
		chance *= _p_drawn(copies, draws, deck.size())
		for card: TileCard in deck:
			if not taken.has(card) and _fills(card, need):
				taken[card] = true
				break
	return chance


func _hand_has(scenario: Dictionary, card_id: String) -> bool:
	for card: TileCard in scenario["hand"]:
		if card.id == card_id:
			return true
	return false


## Chance at least one of copies cards is among draws cards taken from a pile of pile_size.
func _p_drawn(copies: int, draws: int, pile_size: int) -> float:
	if copies <= 0 or draws <= 0 or pile_size <= 0:
		return 0.0
	if draws >= pile_size:
		return 1.0
	var miss := 1.0
	for i in draws:
		var left := pile_size - i
		miss *= float(maxi(0, left - copies)) / float(left)
		if miss <= 0.0:
			return 1.0
	return 1.0 - miss


## What a discard is worth for the Day's plans: the extra draws it buys, less the hand it throws
## away. Every plan on the board and in hand is counted.
func _discard_plan_gain() -> float:
	var gain := 0.0
	var now := _scenario_now()
	var after := _scenario_after_discard()
	for segment in _segment_count():
		for plan: Dictionary in await _plans_on(segment):
			gain += _plan_ev(plan, after, []) - _plan_ev(plan, now, [])
	return gain

#endregion


## Day-end Gold for the different Meals on the board (EconomyManager.get_unique_meal_day_gold): a Meal
## whose id is not on the board yet is worth its average share every Day it stays, today included.
func _unique_meal_gold(card: TileCard) -> float:
	if not EconomyManager.UNIQUE_MEAL_GOLD_ENABLED or card.type != TileCard.TileCardType.MEAL:
		return 0.0
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if cell.active_tile_card != null and cell.active_tile_card.id == card.id:
			return 0.0
	var days := float(_merchants_left() + 1)
	var share := float(EconomyManager.GOLD_PER_UNIQUE_MEAL_SET) / float(EconomyManager.UNIQUE_MEALS_PER_GOLD)
	return share * days * _gold_value()


func _station_progress_bonus(card: TileCard, cell: BoardCell) -> float:
	if card.type == TileCard.TileCardType.MEAL or runner.map.is_meal_slot(cell.coordinates):
		return 0.0
	var segment_index: int = runner.map.get_segment_index(cell.coordinates)
	# A row's type is set in Prep: progress counts toward that type's setup until it is met.
	var station_type := StationManager.get_station_type(segment_index)
	if station_type != null and StationManager.is_setup_met(segment_index):
		return 0.0
	var cards: Array[TileCard] = runner.map.get_regular_tile_cards(segment_index)
	var before := _type_missing(station_type, cards) if station_type != null else _closest_type_missing(cards)
	cards.append(card)
	var after := _type_missing(station_type, cards) if station_type != null else _closest_type_missing(cards)
	if after >= before:
		return 0.0
	return _market * STATION_PROGRESS_SHARE / float(1 + after)


func _type_missing(station_type: StationType, cards: Array[TileCard]) -> int:
	var missing := 0
	var counts: Dictionary = station_type.missing_counts(cards)
	for tag: StringName in counts:
		missing += int(counts[tag])
	return missing


func _closest_type_missing(cards: Array[TileCard]) -> int:
	var best := 1 << 30
	for station_type: StationType in StationManager.get_station_types():
		var missing := 0
		var counts: Dictionary = station_type.missing_counts(cards)
		for tag: StringName in counts:
			missing += int(counts[tag])
		best = mini(best, missing)
	return best


func _slot_cost() -> float:
	var total := 0
	var occupied := 0
	for cell: BoardCell in runner.map.get_cells_in_trigger_order():
		if cell.is_placement_blocked() and cell.active_tile_card == null:
			continue
		total += 1
		if cell.active_tile_card != null:
			occupied += 1
	if total <= 0:
		return 0.0
	return _market * SLOT_COST_SHARE * float(occupied) / float(total)


## A shuffled-in card is drawn about this often a Day: 1 while the deck is small, less as it grows.
func _deck_draw_share() -> float:
	return clampf(float(DRAWS_PER_DAY) / float(maxi(1, DeckManager.deck_size() + 1)), 0.25, 1.0)

#endregion


## Whether this bot thinks of the Discard button. A subclass can say no.
func _may_discard() -> bool:
	return true
