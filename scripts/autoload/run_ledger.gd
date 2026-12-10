extends RunStateOwner

## Queryable tallies for payoff cards and end-of-run displays.
## Fires by kind/type, dishes plated, card consumes, and condiment uses are run-scoped.
## Only retriggers_this_hour resets each Hour. dishes_plated_today is the one Day tally: it follows
## GameManager.current_round, so it resets itself when the Day changes.
## Gold Day spend lives on EconomyManager. Day rating lives on GameManager round score.

## Total card fires this run. Game-over UI reads this through GameManager.total_card_activations.
var total_fires: int = 0
var fires_by_kind: Dictionary[String, int] = {}
var fires_by_type: Dictionary[String, int] = {}
var dishes_plated: int = 0
## Meals served this Day (retriggered serves count). dishes_plated_day is the Day they belong to.
var dishes_plated_today: int = 0
var dishes_plated_day: int = -1
## Meal id -> serves this run, and the Meal served most (ties: the one that got there first).
var meal_serves: Dictionary[String, int] = {}
var top_meal_id: String = ""
## Meal id -> serves today. Follows dishes_plated_day like dishes_plated_today.
var meal_serves_today: Dictionary[String, int] = {}
## Every serve today, in order (retriggered serves included). Entries: id, course (int), family
## (int), segment, turn, appetizer_bonus (the +Mult each Main served later today gains from it).
## Follows dishes_plated_day. Meal rules read it for "earlier this Day".
var serves_today: Array = []
## Stars added to placed cards anywhere on the board today (Beurre Blanc Cod). Follows dishes_plated_day.
var stars_added_today: int = 0
## Gifts a served Meal left for the next Station down (board position). See NextStationGift.
## Follows dishes_plated_day: whatever the target never cooked for is gone at Day end.
var next_station_gifts: Array[NextStationGift] = []
var cards_destroyed: int = 0
var condiments_used: int = 0
var retriggers_this_hour: int = 0
## Every card played this Turn, in order (TileCard.play_on). Entries: id, type (int), kinds (Array of
## String, first = primary kind), segment, coords ([x, y]), merged (bool). Cleared when a Turn starts,
## so the cooking Station still reads this Turn's plays after End Turn.
var turn_plays: Array = []
var retriggers_this_run: int = 0

#region Run peaks
## Run bests for lifetime stats (GameManager.build_run_snapshot). Saved.
var peak_triggers_single_turn: int = 0
var peak_segment_score_single_turn: int = 0
var peak_gold_held: int = 0
## Card triggers so far this Hour. Not saved; GameManager.reset_turn_counters clears it.
var _turn_trigger_count: int = 0
#endregion


func _ready() -> void:
	EventBus.turn_started.connect(_on_turn_started)


func reset_for_new_run() -> void:
	total_fires = 0
	fires_by_kind.clear()
	fires_by_type.clear()
	dishes_plated = 0
	dishes_plated_today = 0
	dishes_plated_day = -1
	meal_serves.clear()
	top_meal_id = ""
	meal_serves_today.clear()
	serves_today.clear()
	stars_added_today = 0
	next_station_gifts.clear()
	EventBus.next_station_gifts_changed.emit()
	cards_destroyed = 0
	condiments_used = 0
	retriggers_this_run = 0
	peak_triggers_single_turn = 0
	peak_segment_score_single_turn = 0
	peak_gold_held = 0
	_turn_trigger_count = 0
	_reset_hour_counters()


func run_state_key() -> String:
	return "run_ledger"


func restores_after_map() -> bool:
	return true


func capture_run_state() -> Dictionary:
	return {
		"total_fires": total_fires,
		"fires_by_kind": fires_by_kind.duplicate(),
		"fires_by_type": fires_by_type.duplicate(),
		"dishes_plated": dishes_plated,
		"dishes_plated_today": dishes_plated_today,
		"dishes_plated_day": dishes_plated_day,
		"meal_serves": meal_serves.duplicate(),
		"top_meal_id": top_meal_id,
		"meal_serves_today": meal_serves_today.duplicate(),
		"serves_today": serves_today.duplicate(true),
		"stars_added_today": stars_added_today,
		"next_station_gifts": _gifts_to_save(),
		"cards_destroyed": cards_destroyed,
		"condiments_used": condiments_used,
		"retriggers_this_hour": retriggers_this_hour,
		"turn_plays": turn_plays.duplicate(true),
		"retriggers_this_run": retriggers_this_run,
		"peak_gold_held": peak_gold_held,
		"peak_segment_score_single_turn": peak_segment_score_single_turn,
		"peak_triggers_single_turn": peak_triggers_single_turn,
	}


func apply_run_state(state: Dictionary) -> void:
	total_fires = int(state.get("total_fires", 0))
	fires_by_kind.assign(state.get("fires_by_kind", {}) as Dictionary)
	fires_by_type.assign(state.get("fires_by_type", {}) as Dictionary)
	dishes_plated = int(state.get("dishes_plated", 0))
	dishes_plated_today = int(state.get("dishes_plated_today", 0))
	dishes_plated_day = int(state.get("dishes_plated_day", -1))
	meal_serves.assign(state.get("meal_serves", {}) as Dictionary)
	top_meal_id = str(state.get("top_meal_id", ""))
	meal_serves_today.assign(state.get("meal_serves_today", {}) as Dictionary)
	serves_today = (state.get("serves_today", []) as Array).duplicate(true)
	stars_added_today = int(state.get("stars_added_today", 0))
	next_station_gifts = _gifts_from_save(state.get("next_station_gifts", []) as Array)
	cards_destroyed = int(state.get("cards_destroyed", 0))
	condiments_used = int(state.get("condiments_used", 0))
	retriggers_this_hour = int(state.get("retriggers_this_hour", 0))
	turn_plays = (state.get("turn_plays", []) as Array).duplicate(true)
	retriggers_this_run = int(state.get("retriggers_this_run", 0))
	peak_gold_held = int(state.get("peak_gold_held", 0))
	peak_segment_score_single_turn = int(state.get("peak_segment_score_single_turn", 0))
	peak_triggers_single_turn = int(state.get("peak_triggers_single_turn", 0))


## Called from GameManager.register_tile_card_activation after this Hour's count is updated.
## is_retrigger is computed once from the Hour identity map, not scanned again here.
func record_card_fired(card: TileCard, is_retrigger: bool = false) -> void:
	if card == null:
		return
	total_fires += 1
	_bump(fires_by_type, _type_key(card.type))
	for tag: StringName in TileCard.queryable_kind_tags(card):
		_bump(fires_by_kind, String(tag))
	if is_retrigger:
		retriggers_this_hour += 1
		retriggers_this_run += 1


## A card from the hand landed on cell (placed or merged). Call after the board changed.
func record_card_played(card: TileCard, cell: BoardCell, merged: bool) -> void:
	if card == null or cell == null or cell.map == null:
		return
	var kinds: Array = []
	for tag: StringName in TileCard.queryable_kind_tags(card):
		kinds.append(String(tag))
	turn_plays.append({
		"id": card.id,
		"type": int(card.type),
		"kinds": kinds,
		"segment": cell.map.get_segment_index(cell.coordinates),
		"coords": [cell.coordinates.x, cell.coordinates.y],
		"merged": merged,
	})


func record_dish_plated(meal: TileCard = null, segment: int = -1, appetizer_bonus: float = 0.0) -> void:
	dishes_plated += 1
	_sync_plated_day()
	dishes_plated_today += 1
	if meal == null:
		return
	_bump(meal_serves, meal.id)
	_bump(meal_serves_today, meal.id)
	var as_meal := meal as MealCard
	serves_today.append({
		"id": meal.id,
		"course": int(as_meal.course) if as_meal != null else 0,
		"family": int(as_meal.family) if as_meal != null else 0,
		"segment": segment,
		"turn": GameManager.get_turn_number(),
		"appetizer_bonus": appetizer_bonus,
	})
	if top_meal_id != meal.id and meal_serves[meal.id] > meal_serves.get(top_meal_id, 0):
		top_meal_id = meal.id


## Times this Meal has been served today, the serve being recorded included.
func meal_serves_today_of(meal_id: String) -> int:
	_sync_plated_day()
	return meal_serves_today.get(meal_id, 0)


## Serves recorded today, oldest first. See serves_today.
func get_serves_today() -> Array:
	_sync_plated_day()
	return serves_today


## A placed card gained stars (CondimentBoardEffects.star_up_placed_at).
func record_stars_added(count: int = 1) -> void:
	_sync_plated_day()
	stars_added_today += maxi(count, 0)


func get_stars_added_today() -> int:
	_sync_plated_day()
	return stars_added_today


## A served Meal left a gift for the Station at target (board position). See next_station_gifts.
func add_next_station_gift(target: int, giver_id: String, kind: NextStationGift.Kind, scale: float = 1.0) -> void:
	_sync_plated_day()
	next_station_gifts.append(NextStationGift.create(target, giver_id, kind, scale))
	EventBus.next_station_gifts_changed.emit()


## Gifts of every kind waiting for or given to the Station at target today.
func get_next_station_gifts(target: int) -> Array[NextStationGift]:
	_sync_plated_day()
	var found: Array[NextStationGift] = []
	for gift: NextStationGift in next_station_gifts:
		if gift.target == target:
			found.append(gift)
	return found


## Gifts of one kind waiting for or given to the Station at target today.
func get_next_station_gifts_of_kind(target: int, kind: NextStationGift.Kind) -> Array[NextStationGift]:
	var found: Array[NextStationGift] = []
	for gift: NextStationGift in get_next_station_gifts(target):
		if gift.kind == kind:
			found.append(gift)
	return found


func _gifts_to_save() -> Array:
	var saved: Array = []
	for gift: NextStationGift in next_station_gifts:
		saved.append(gift.to_dict())
	return saved


## Entries with an unknown kind are dropped.
func _gifts_from_save(saved: Array) -> Array[NextStationGift]:
	var gifts: Array[NextStationGift] = []
	for entry: Variant in saved:
		if not entry is Dictionary:
			continue
		var gift := NextStationGift.from_dict(entry as Dictionary)
		if gift != null:
			gifts.append(gift)
	return gifts


## Different Meals served today.
func different_meals_today() -> int:
	_sync_plated_day()
	return meal_serves_today.size()


func _sync_plated_day() -> void:
	if dishes_plated_day == GameManager.current_round:
		return
	dishes_plated_day = GameManager.current_round
	dishes_plated_today = 0
	meal_serves_today.clear()
	serves_today.clear()
	stars_added_today = 0
	next_station_gifts.clear()


func record_card_destroyed(card: TileCard) -> void:
	if card == null:
		return
	cards_destroyed += 1


func record_condiment_used() -> void:
	condiments_used += 1


func _on_turn_started() -> void:
	_reset_hour_counters()


## Hour keys only. Add new Hour maps here when a card needs this-Hour fires, not Day or run.
#region Run peaks

## A card triggered this Hour (GameManager.register_tile_card_activation).
func record_turn_trigger() -> void:
	_turn_trigger_count += 1
	peak_triggers_single_turn = maxi(peak_triggers_single_turn, _turn_trigger_count)


func reset_turn_trigger_count() -> void:
	_turn_trigger_count = 0


func record_turn_segment_peaks(segment_contributions: Array[int]) -> void:
	for contribution in segment_contributions:
		peak_segment_score_single_turn = maxi(peak_segment_score_single_turn, contribution)
	peak_triggers_single_turn = maxi(peak_triggers_single_turn, _turn_trigger_count)


func record_peak_gold_held(amount: int) -> void:
	peak_gold_held = maxi(peak_gold_held, amount)

#endregion


func _reset_hour_counters() -> void:
	retriggers_this_hour = 0
	turn_plays.clear()


func _bump(store: Dictionary[String, int], key: String, amount: int = 1) -> void:
	store[key] = store.get(key, 0) + amount


func _type_key(card_type: TileCard.TileCardType) -> String:
	var key: Variant = TileCard.TileCardType.find_key(card_type)
	if key == null:
		return str(int(card_type))
	return String(key)

