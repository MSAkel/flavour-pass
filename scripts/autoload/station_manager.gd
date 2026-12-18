extends RunStateOwner

## Run-long station state (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc
## "Fresh Board Each Day"):
## - Each row's type is set by the player in Prep (set_station_type); the board's cards never form or
##   switch a type. A type's level perk and perks work only while the row's regular spots meet its
##   setup (setup_met). Meals go only on a Station whose type is home to their family
##   (StationType.home_families, is_meal_home); a type change in Prep sends the Meals that are no
##   longer home back to the hand. Stations have no family rules.
## - Level 3 and level 6 picks (CHOICE_LEVEL, CAPSTONE_LEVEL): the first time a type reaches one, the
##   player keeps one of its choice_options or capstone_options (a chef who takes every Station pick
##   keeps them all). The pick is stored as an owned perk in PerkManager, so it works on every row of
##   that type. An Hour waits on it (BoardTurnResolver); StationPerkPick shows it.
## - Levels belong to the Station type, not the row: a type keeps its level when it moves rows, and
##   two rows of one type share it. A level comes from Meals served on that type (LEVEL_THRESHOLDS,
##   then one more level every step past the last) plus the free levels given at Night
##   (add_free_level). Levels have no cap; each adds flat Flavour (the type's level perks, extended
##   past the last) and +LEVEL_MULT_STEP Mult to the Station when it cooks.
## Every change emits EventBus.station_state_changed. The board, badges and chips redraw from it.
## Perks live on StationPerk resources; this manager calls their hooks (see station_perk.gd).

const STATION_TYPE_PATHS: Array[String] = [
	"res://resources/stations/grilling_station.tres",
	"res://resources/stations/cold_station.tres",
	"res://resources/stations/fish_station.tres",
	"res://resources/stations/pastry_station.tres",
	"res://resources/stations/sauce_station.tres",
	"res://resources/stations/roasting_station.tres",
	"res://resources/stations/bar_station.tres",
	"res://resources/stations/fry_station.tres",
]
## Total Meals served on a type to reach levels 2 to 6 (about 1 per 3 Meals); past the last, one more
## level every (last - previous) Meals. Some chefs change these per type (get_level_thresholds).
const LEVEL_THRESHOLDS: Array[int] = [3, 6, 9, 12, 15]
const START_LEVEL := 1
## The last level with an authored level perk. Levels go past it (no cap).
const MAX_LEVEL := START_LEVEL + 5
## +Mult a Station gets when it cooks for each level above 1. Untuned.
const LEVEL_MULT_STEP := 1.0
## Free levels the player assigns each Night. Untuned.
const FREE_LEVELS_PER_NIGHT := 2
## Most of the Night's free levels one Station type takes each Night (user, Dec 18 2026). Only the
## Night's free levels; other add_free_level callers (Promotion) are not capped.
const FREE_LEVELS_PER_STATION_PER_NIGHT := 1
const MEAL_SLOT_UNLOCK_LEVEL := 3
## Levels whose first reach asks for a perk pick (the type's choice_options, then capstone_options).
const CHOICE_LEVEL := 3
const CAPSTONE_LEVEL := 6
const BASE_STATION_NAME := "Station"
## Station levelling. Off: Stations stay at level 1 (served Meals are still counted) and a
## difficulty-locked second Meal slot is open.
const LEVELING_ENABLED := true  # Kept on purpose (user, Dec 8); revisit in a future cleanup.
## Station badges and Station info (Board, StationBoardOverlay). Off hides them;
## Meal slot fills stay and Station types still form.
const SHOW_STATION_UI := true  # Kept on purpose (user, Dec 8); revisit in a future cleanup.

## A level pick was made (or dropped). BoardTurnResolver waits on this mid-Hour.
signal choice_resolved(type_id: String)


## One station's run state. type is null for a base station (the player sets it in Prep).
## state holds perk progress (counters, flags). It must stay JSON friendly and resets with the type.
class Station:
	var type: StationType = null
	var served := 0
	var level := START_LEVEL
	var state: Dictionary = {}
	## Difficulty lock: the second Meal slot stays shut until MEAL_SLOT_UNLOCK_LEVEL. Set per run.
	var meal_slot_locked := false
	## False while a typed station's regular spots no longer meet its setup: its perks are off.
	var setup_met := true

	func to_dict() -> Dictionary:
		return {
			"type_id": type.id if type != null else "",
			"served": served,
			"level": level,
			"state": state.duplicate(true),
			"meal_slot_locked": meal_slot_locked,
			"setup_met": setup_met,
		}


var _types: Array[StationType] = []
## Station type id -> {"served": int, "bonus": int, "picks": Array of levels}: Meals served on that
## type, free levels and the level picks already made.
var _type_progress: Dictionary = {}
## Level picks waiting on the player, oldest first: {"type": type id, "level": CHOICE_LEVEL or
## CAPSTONE_LEVEL}.
var _pending_picks: Array[Dictionary] = []
var _types_by_id: Dictionary = {}
var _stations: Array[Station] = []
## Live board. Board registers itself, so headless boards work without the main scene.
var _board: Board = null
## True while a deferred evaluate_station_types is waiting for the end of the frame.
var _evaluation_queued := false


func _ready() -> void:
	for path: String in STATION_TYPE_PATHS:
		var station_type := load(path) as StationType
		if station_type == null:
			push_error("StationManager: missing station type at %s." % path)
			continue
		_types.append(station_type)
		_types_by_id[station_type.id] = station_type
	_reset_stations()
	EventBus.card_played.connect(_on_card_played)
	EventBus.turn_started.connect(evaluate_station_types)


func bind_board(board: Board) -> void:
	_board = board


func unbind_board(board: Board) -> void:
	if _board == board:
		_board = null


func get_board() -> Board:
	return _board


func reset_for_new_run() -> void:
	_reset_stations()
	_type_progress.clear()
	_pending_picks.clear()
	_roll_meal_slot_locks()
	_emit_all_changed()


## Picks which stations lock their second Meal slot for this run. Seeded, so a seed replays it.
func _roll_meal_slot_locks() -> void:
	var count := mini(
		Difficulty.get_locked_meal_slot_station_count(GameManager.selected_difficulty),
		_stations.size()
	)
	var order: Array = range(_stations.size())
	RunRng.shuffle_with(RunRng.create_rng("meal_slot_locks"), order)
	for i in _stations.size():
		_stations[i].meal_slot_locked = false
	for i in count:
		_stations[int(order[i])].meal_slot_locked = true


func _reset_stations() -> void:
	_stations.clear()
	for _i in BoardLayout.BOARD_ROW_LENGTHS.size():
		_stations.append(Station.new())


#region --- Queries ---

func get_station_type(segment_index: int) -> StationType:
	var station := _station(segment_index)
	return station.type if station != null else null


func get_station_type_id(segment_index: int) -> String:
	var station_type := get_station_type(segment_index)
	return station_type.id if station_type != null else ""


func get_station_name(segment_index: int) -> String:
	var station_type := get_station_type(segment_index)
	return station_type.display_name if station_type != null else BASE_STATION_NAME


func get_level(segment_index: int) -> int:
	return get_type_level(get_station_type_id(segment_index))


## A Station type's level: from Meals served on it (get_level_thresholds, extended past the last)
## plus its free levels. START_LEVEL for "" (a base row).
func get_type_level(type_id: String) -> int:
	if type_id.is_empty():
		return START_LEVEL
	var progress: Dictionary = _type_progress.get(type_id, {})
	return _level_for_served(get_station_type_by_id(type_id), int(progress.get("served", 0))) + int(progress.get("bonus", 0))


func get_type_served(type_id: String) -> int:
	return int((_type_progress.get(type_id, {}) as Dictionary).get("served", 0))


func _level_for_served(station_type: StationType, served: int) -> int:
	var thresholds := get_level_thresholds(station_type)
	var level := START_LEVEL
	for threshold: int in thresholds:
		if served >= threshold:
			level += 1
	if not thresholds.is_empty() and served > thresholds[thresholds.size() - 1]:
		var step := _past_step(thresholds)
		level += (served - thresholds[thresholds.size() - 1]) / step
	return level


static func _past_step(thresholds: Array[int]) -> int:
	if thresholds.size() < 2:
		return 3
	return maxi(1, thresholds[thresholds.size() - 1] - thresholds[thresholds.size() - 2])


## One free level for a type (the Night's free levels, perks).
func add_free_level(type_id: String, levels: int = 1) -> void:
	if type_id.is_empty() or levels <= 0:
		return
	var before := get_type_level(type_id)
	var progress := _progress_for(type_id)
	progress["bonus"] = int(progress.get("bonus", 0)) + levels
	for seg in _stations.size():
		if get_station_type_id(seg) == type_id:
			EventBus.station_leveled_up.emit(seg, get_level(seg))
			EventBus.station_state_changed.emit(seg)
	_queue_level_picks(type_id, before, get_type_level(type_id))


## The type's progress entry, made on first use.
func _progress_for(type_id: String) -> Dictionary:
	if not _type_progress.has(type_id):
		_type_progress[type_id] = {"served": 0, "bonus": 0, "picks": []}
	return _type_progress[type_id] as Dictionary


## True when the station has a type and its regular spots still meet that type's setup.
func is_setup_met(segment_index: int) -> bool:
	var station := _station(segment_index)
	return station != null and station.type != null and station.setup_met


## True when the station's perks work right now: typed and its setup met.
func are_perks_on(segment_index: int) -> bool:
	return is_setup_met(segment_index)


func get_served(segment_index: int) -> int:
	return get_type_served(get_station_type_id(segment_index))


func get_station_count() -> int:
	return _stations.size()


## Level 2 to 6 thresholds for a station of this type with the current chef and difficulty.
## Difficulty adds its extra Meals per step, so the nth threshold rises by n times that.
func get_level_thresholds(station_type: StationType) -> Array[int]:
	var thresholds := GameManager.chef.level_thresholds(station_type, LEVEL_THRESHOLDS)
	if thresholds.size() != LEVEL_THRESHOLDS.size():
		thresholds = LEVEL_THRESHOLDS
	var extra := Difficulty.get_station_level_extra_meals(GameManager.selected_difficulty)
	if extra <= 0:
		return thresholds
	var scaled: Array[int] = []
	for i in thresholds.size():
		scaled.append(thresholds[i] + extra * (i + 1))
	return scaled


## Meals served needed for the next level, or -1 at max level.
## Free levels count as levels, so this is the served count the next served-Meal level needs.
func get_next_threshold(segment_index: int) -> int:
	var station_type := get_station_type(segment_index)
	if station_type == null:
		return -1
	var served := get_served(segment_index)
	var thresholds := get_level_thresholds(station_type)
	for threshold: int in thresholds:
		if served < threshold:
			return threshold
	var step := _past_step(thresholds)
	var last := thresholds[thresholds.size() - 1] if not thresholds.is_empty() else 0
	return last + step * ((served - last) / step + 1)


## Meals served needed for the current level. 0 at the starting level.
func get_current_threshold(segment_index: int) -> int:
	var next := get_next_threshold(segment_index)
	if next < 0:
		return 0
	var station_type := get_station_type(segment_index)
	var thresholds := get_level_thresholds(station_type)
	var previous := 0
	for threshold: int in thresholds:
		if threshold >= next:
			return previous
		previous = threshold
	return next - _past_step(thresholds)


## Every station type, in the order evaluate_station_types tries them.
## The Station type with this id ("fry_station"), or null.
func get_station_type_by_id(station_id: String) -> StationType:
	for station_type: StationType in get_station_types():
		if station_type.id == station_id:
			return station_type
	return null


func get_station_types() -> Array[StationType]:
	return _types


## Perks active on a station right now: the level perk and the perks owned for its type (level 3
## and 6 picks, PerkManager). None while its setup is broken.
func get_active_perks(segment_index: int) -> Array[StationPerk]:
	var perks: Array[StationPerk] = []
	var station_type := get_station_type(segment_index)
	if station_type == null or not are_perks_on(segment_index):
		return perks
	var level_perk := station_type.perk_for_level(get_level(segment_index))
	if level_perk != null:
		perks.append(level_perk)
	for perk: StationPerk in PerkManager.station_perks_for_type(station_type.id):
		if perk.enabled:
			perks.append(perk)
	return perks


## True when the row's type is home to the Meal's family, so the Meal may sit on its Meal slots.
## A row with no type is home to no Meal.
func is_meal_home(segment_index: int, meal: TileCard) -> bool:
	var station_type := get_station_type(segment_index)
	return station_type != null and meal is MealCard and station_type.is_home_to(meal as MealCard)


## True when at least one row has a type (Start Service needs one).
func has_any_station_type() -> bool:
	for station: Station in _stations:
		if station.type != null:
			return true
	return false


## +Mult the row's level gives the Station when it cooks (LEVEL_MULT_STEP per level above 1), while
## its setup is met.
func get_level_station_mult(segment_index: int) -> float:
	if get_station_type(segment_index) == null or not are_perks_on(segment_index):
		return 0.0
	return LEVEL_MULT_STEP * float(get_level(segment_index) - START_LEVEL)


## Flat Flavour of this station's current level perk. Spill-over perks (Charred Vegetables) lend it.
func get_level_flat_flavour(segment_index: int) -> int:
	var station_type := get_station_type(segment_index)
	if station_type == null or not are_perks_on(segment_index):
		return 0
	var level_perk := station_type.perk_for_level(get_level(segment_index))
	return level_perk.flat_flavour if level_perk != null else 0


## True when this station's second Meal slot is locked by difficulty until MEAL_SLOT_UNLOCK_LEVEL.
func has_meal_slot_lock(segment_index: int) -> bool:
	var station := _station(segment_index)
	return station != null and station.meal_slot_locked


func is_meal_slot_unlocked(segment_index: int, meal_slot_index: int) -> bool:
	if meal_slot_index <= 0 or not has_meal_slot_lock(segment_index) or not LEVELING_ENABLED:
		return true
	return get_level(segment_index) >= MEAL_SLOT_UNLOCK_LEVEL


## True for a difficulty-locked second Meal slot on a station below level 3.
func is_meal_slot_locked(coords: Vector2i) -> bool:
	if _board == null:
		return false
	var meal_slot_index := _board.get_meal_slot_index(coords)
	if meal_slot_index < 0:
		return false
	return not is_meal_slot_unlocked(_board.get_segment_index(coords), meal_slot_index)

#endregion --- Queries ---


#region --- Helpers for perk scripts ---

## Perk progress for a station. Reset when the station loses its type.
func get_state(segment_index: int) -> Dictionary:
	var station := _station(segment_index)
	return station.state if station != null else {}


## Rows either side of this one that are on the board.
func adjacent_segments(segment_index: int) -> Array[int]:
	var result: Array[int] = []
	for side: int in [segment_index - 1, segment_index + 1]:
		if side >= 0 and side < _stations.size():
			result.append(side)
	return result


## The row that triggers right after this one, or -1 for the bottom station.
func next_segment(segment_index: int) -> int:
	var next := segment_index + 1
	return next if next < _stations.size() else -1


## Stations of this type whose setup is met (partner perks such as Pub Grub read these).
func segments_of_type(type_id: String) -> Array[int]:
	var result: Array[int] = []
	for i in _stations.size():
		if get_station_type_id(i) == type_id and is_setup_met(i):
			result.append(i)
	return result


func is_type_present(type_id: String) -> bool:
	return not segments_of_type(type_id).is_empty()


func is_type_adjacent(segment_index: int, type_id: String) -> bool:
	for side: int in adjacent_segments(segment_index):
		if get_station_type_id(side) == type_id and is_setup_met(side):
			return true
	return false


## 1 on the Day's first Hour.
func hour_number() -> int:
	return maxi(1, GameManager.get_turn_number())


## Meal cells on a row (Meal slots that hold a Meal), in trigger order.
func meal_cells(segment_index: int) -> Array[BoardCell]:
	var result: Array[BoardCell] = []
	if _board == null or segment_index < 0 or segment_index >= _board.get_segment_count():
		return result
	for cell: BoardCell in _board.get_cells_in_segment(segment_index):
		if cell.active_tile_card is MealCard:
			result.append(cell)
	return result


## Ingredient cells on a row, in trigger order.
func ingredient_cells(segment_index: int) -> Array[BoardCell]:
	var result: Array[BoardCell] = []
	if _board == null or segment_index < 0 or segment_index >= _board.get_segment_count():
		return result
	for cell: BoardCell in _board.get_cells_in_segment(segment_index):
		var card := cell.active_tile_card
		if card != null and card.type == TileCard.TileCardType.INGREDIENT:
			result.append(cell)
	return result


## Regular-spot cards on a row.
func station_cards(segment_index: int) -> Array[TileCard]:
	if _board == null:
		return []
	return _board.get_regular_tile_cards(segment_index)


func segment_of_tile(tile: BoardCell) -> int:
	if tile == null or tile.map == null:
		return -1
	return tile.map.get_segment_index(tile.coordinates)


## True when the Meal is of course (MealCard.Course): its own course, or one a perk on its station
## adds (Fish & Chips).
func meal_is_course(meal: MealCard, tile: BoardCell, course: int) -> bool:
	if meal == null:
		return false
	if int(meal.course) == course:
		return true
	var seg := segment_of_tile(tile)
	if seg < 0:
		return false
	for perk: StationPerk in get_active_perks(seg):
		if perk.meal_counts_as_course(seg, meal, course):
			return true
	return false


## True when the Meal is of family (MealCard.Family).
func meal_in_family(meal: MealCard, family: int) -> bool:
	return meal != null and int(meal.family) == family


## True for a Meal whose ability gives to the next Station (the old Sauce & Dip Meals).
func meal_gives_to_next_station(meal: MealCard) -> bool:
	return meal != null and meal.gives_to_next_station()


## True when a perk on the card's station makes the Deep Fryer trigger it once more (Tempura).
func gets_extra_fryer_trigger(tile: BoardCell, card: TileCard) -> bool:
	var seg := segment_of_tile(tile)
	if seg < 0:
		return false
	for perk: StationPerk in get_active_perks(seg):
		if perk.gets_extra_fryer_trigger(seg, card):
			return true
	return false


## Garnishes target from a card's activation, stacks times, with the usual float. Returns false at the cap.
func garnish_from(source_tile: BoardCell, source_card: TileCard, target: TileCard, stacks: int = 1) -> bool:
	if target == null:
		return false
	var landed := false
	for _i in maxi(stacks, 1):
		if target.add_garnish():
			landed = true
	if landed and source_card != null and source_tile != null:
		source_card._create_garnish_floating_text(source_tile, target)
	return landed


#endregion --- Helpers for perk scripts ---


#region --- Perks ---

## Whole-activation scale from station perks and from cards on the same station.
func output_scale_for(tile: BoardCell, card: TileCard) -> float:
	if tile == null or tile.map == null or card == null:
		return 1.0
	var segment_index := tile.map.get_segment_index(tile.coordinates)
	var scale := 1.0
	for perk: StationPerk in get_active_perks(segment_index):
		scale *= perk.output_scale_on_station(segment_index, tile, card)
	for other in _stations.size():
		if other == segment_index:
			continue
		for perk: StationPerk in get_active_perks(other):
			scale *= perk.output_scale_elsewhere(other, segment_index, tile, card)
	for cell: BoardCell in tile.map.get_cells_in_segment(segment_index):
		var neighbour := cell.active_tile_card
		if neighbour != null and neighbour != card:
			scale *= neighbour.station_output_scale_for(card)
	scale *= TechniqueManager.output_scale_for(tile, card)
	return scale


## Flat Flavour station perks add to an Ingredient's base amount, before every multiplier.
## Run-long Flavour a card gained (TileCard.RUN_FLAVOUR_KEY: Well-Seasoned Pan, Rendering) joins it,
## for Ingredients and Kitchenware.
func flat_flavour_bonus_for(tile: BoardCell, card: TileCard) -> int:
	if tile == null or tile.map == null or card == null:
		return 0
	var growth := card.run_flavour_growth()
	if card.type != TileCard.TileCardType.INGREDIENT or card.product != TileCard.Product.FLAVOUR:
		return maxi(growth, 0) if card.type == TileCard.TileCardType.KITCHENWARE else 0
	var segment_index := tile.map.get_segment_index(tile.coordinates)
	var bonus := growth
	for perk: StationPerk in get_active_perks(segment_index):
		bonus += perk.flat_flavour_on_station(segment_index, tile, card)
	for other in _stations.size():
		if other == segment_index:
			continue
		for perk: StationPerk in get_active_perks(other):
			bonus += perk.flat_flavour_elsewhere(other, segment_index, tile, card)
	return maxi(bonus, 0)


## Flavour the perks on a Meal's station add to its own output, before its scales (MealCard).
func meal_flavour_for(tile: BoardCell, meal: MealCard, preview: bool) -> float:
	var seg := segment_of_tile(tile)
	if seg < 0 or meal == null:
		return 0.0
	var total := 0.0
	for perk: StationPerk in get_active_perks(seg):
		total += perk.meal_flavour(seg, tile, meal, preview)
	return total


## +Mult the perks on a Meal's station add to its own output, before its scales (MealCard).
func meal_additive_mult_for(tile: BoardCell, meal: MealCard, preview: bool) -> float:
	var seg := segment_of_tile(tile)
	if seg < 0 or meal == null:
		return 0.0
	var total := 0.0
	for perk: StationPerk in get_active_perks(seg):
		total += perk.meal_additive_mult(seg, tile, meal, preview)
	return total


## A card was triggered again (BoardTurnResolver, after a queued trigger resolved).
func on_card_retriggered(tile: BoardCell, card: TileCard) -> void:
	var seg := segment_of_tile(tile)
	if seg < 0 or card == null:
		return
	for perk: StationPerk in get_active_perks(seg):
		perk.on_card_retriggered(seg, tile, card)


func before_card_triggers(tile: BoardCell, card: TileCard) -> void:
	var seg := segment_of_tile(tile)
	if seg < 0:
		return
	for perk: StationPerk in get_active_perks(seg):
		perk.before_card_triggers(seg, tile, card)


func after_card_triggered(tile: BoardCell, card: TileCard) -> void:
	var seg := segment_of_tile(tile)
	if seg < 0:
		return
	for perk: StationPerk in get_active_perks(seg):
		perk.after_card_triggered(seg, tile, card)


## Every station's perks see every served Meal, so cross-station perks (Digestif) can react.
func on_meal_served(tile: BoardCell, meal: MealCard) -> void:
	var meal_seg := segment_of_tile(tile)
	for seg in _stations.size():
		for perk: StationPerk in get_active_perks(seg):
			perk.on_meal_served(seg, meal_seg, tile, meal)


## The cooking Station's cards are done (BoardTurnResolver), before the Techniques' after-the-cards phase.
func on_station_finished(segment_index: int) -> void:
	if _board == null:
		return
	for perk: StationPerk in get_active_perks(segment_index):
		perk.on_station_finished(segment_index, _board)


## Before the first card of an Hour triggers. Clears per-Hour perk flags first.
func on_hour_started() -> void:
	for seg in _stations.size():
		var state := get_state(seg)
		for key: Variant in state.keys():
			if String(key).begins_with("hour_"):
				state.erase(key)
	for seg in _stations.size():
		for perk: StationPerk in get_active_perks(seg):
			perk.on_hour_started(seg)
	# The cooking Station's level +Mult (not Garnished).
	if _board != null and _board.cooking_segment >= 0:
		_board.add_turn_additive_mult_for_segment(_board.cooking_segment, get_level_station_mult(_board.cooking_segment))


## Stations that switched type yesterday get their perks back now (current_round moved on).
func on_day_started() -> void:
	for seg in _stations.size():
		for perk: StationPerk in get_active_perks(seg):
			perk.on_day_started(seg)
	_emit_all_changed()


## Day-end perks, then every Garnish still waiting on the board is cleared.
func on_day_ended() -> void:
	for seg in _stations.size():
		for perk: StationPerk in get_active_perks(seg):
			perk.on_day_ended(seg)
		var state := get_state(seg)
		for key: Variant in state.keys():
			if String(key).begins_with("day_") or String(key).begins_with("hour_"):
				state.erase(key)
	if _board == null:
		return
	for cell: BoardCell in _board.get_cells_in_trigger_order():
		if cell.active_tile_card != null:
			cell.active_tile_card.clear_garnish()

## Where this station's extra Flavour and Mult come from right now, for the Station menu.
## Built by StationBonusBreakdown (station_bonus_breakdown.gd); see there for the row format.
func get_bonus_breakdown(segment_index: int) -> Array[Dictionary]:
	if _board == null or segment_index < 0 or segment_index >= _stations.size():
		var rows: Array[Dictionary] = []
		return rows
	return StationBonusBreakdown.build(_board, segment_index)

#endregion --- Perks ---


#region --- Type and level changes ---

func _on_card_played(_card_ui: CardUI) -> void:
	evaluate_station_types()


## Runs evaluate_station_types once at the end of the frame. Board edits call this, so a swap
## (remove both, then reseat) is judged on the final board, not the half-swapped one.
func queue_type_evaluation() -> void:
	if _evaluation_queued:
		return
	_evaluation_queued = true
	_run_queued_evaluation.call_deferred()


func _run_queued_evaluation() -> void:
	_evaluation_queued = false
	evaluate_station_types()


## Judges every typed row on its regular-spot cards: its family rules and level perk work only
## while its setup is met. Types never form or switch from cards (set_station_type sets them in Prep).
func evaluate_station_types() -> void:
	if _board == null:
		return
	for segment_index in _stations.size():
		var station := _stations[segment_index]
		if station.type == null:
			continue
		var met := station.type.is_satisfied_by(_board.get_regular_tile_cards(segment_index))
		if met != station.setup_met:
			station.setup_met = met
			EventBus.station_state_changed.emit(segment_index)
	EventBus.station_setups_evaluated.emit()


## Steps a row's type through "" (base) and every type, in STATION_TYPE_PATHS order (the Prep
## arrows and the pad). Returns false when it didn't change.
func cycle_station_type(segment_index: int, step: int) -> bool:
	var ids: Array[String] = [""]
	for station_type: StationType in _types:
		ids.append(station_type.id)
	var at := ids.find(get_station_type_id(segment_index))
	for _i in ids.size():
		at = posmod(at + step, ids.size())
		if not is_type_taken(ids[at], segment_index):
			return set_station_type(segment_index, ids[at])
	return false


## True when another row already has this type: a type can be on one row only.
func is_type_taken(type_id: String, except_segment: int = -1) -> bool:
	if type_id.is_empty():
		return false
	for segment_index in _stations.size():
		if segment_index != except_segment and get_station_type_id(segment_index) == type_id:
			return true
	return false


## Sets a row's type ("" for a base row). The player does this in Prep; the type's level comes with
## it (levels belong to the type). Returns false for an unknown id.
func set_station_type(segment_index: int, type_id: String) -> bool:
	var station := _station(segment_index)
	if station == null:
		return false
	var station_type: StationType = null
	if not type_id.is_empty():
		station_type = _types_by_id.get(type_id) as StationType
		if station_type == null:
			return false
	if station.type == station_type:
		return true
	if is_type_taken(type_id, segment_index):
		return false
	station.type = station_type
	station.state = {}
	station.setup_met = station_type != null and _board != null \
		and station_type.is_satisfied_by(_board.get_regular_tile_cards(segment_index))
	_return_away_meals(segment_index)
	EventBus.station_type_changed.emit(segment_index, type_id)
	EventBus.station_state_changed.emit(segment_index)
	if _board != null:
		_board.refresh_board_output_chips()
	return true


## Meals on the row whose family the row's type is no longer home to leave the board, still owned. In
## Prep they go back to the prep hand.
func _return_away_meals(segment_index: int) -> void:
	if _board == null:
		return
	var returned: Array[String] = []
	for cell: BoardCell in meal_cells(segment_index):
		var meal := cell.active_tile_card
		if is_meal_home(segment_index, meal):
			continue
		if MealManager.unplace(_board, cell):
			returned.append(meal.id)
	if not returned.is_empty() and RoundFlow.is_in_prep():
		DeckManager.deal_meals(returned)


## One served Meal. Counts toward the row's type level (only while its setup is met).
func record_serving(segment_index: int) -> void:
	var station := _station(segment_index)
	if station == null or station.type == null or not station.setup_met:
		return
	var type_id := station.type.id
	var before := get_type_level(type_id)
	var progress := _progress_for(type_id)
	progress["served"] = int(progress.get("served", 0)) + 1
	station.served += 1
	if not LEVELING_ENABLED:
		EventBus.station_state_changed.emit(segment_index)
		return
	var after := get_type_level(type_id)
	for level in range(before + 1, after + 1):
		EventBus.station_leveled_up.emit(segment_index, level)
		if level == MEAL_SLOT_UNLOCK_LEVEL and station.meal_slot_locked:
			EventBus.meal_slot_unlocked.emit(segment_index)
	EventBus.station_state_changed.emit(segment_index)
	_queue_level_picks(type_id, before, after)

#endregion --- Type and level changes ---


#region --- Level 3 and level 6 picks ---

func has_pending_choice() -> bool:
	return not _pending_picks.is_empty()


## Type id of the oldest waiting pick, or "".
func get_pending_choice_type() -> String:
	return String(_pending_picks[0]["type"]) if not _pending_picks.is_empty() else ""


## Level of the oldest waiting pick (CHOICE_LEVEL or CAPSTONE_LEVEL), or 0.
func get_pending_choice_level() -> int:
	return int(_pending_picks[0]["level"]) if not _pending_picks.is_empty() else 0


## Perk ids (PerkManager) offered by the oldest waiting pick, in option order.
func get_pending_choice_perk_ids() -> Array[String]:
	var ids: Array[String] = []
	if _pending_picks.is_empty():
		return ids
	var type_id := get_pending_choice_type()
	var station_type := get_station_type_by_id(type_id)
	if station_type == null:
		return ids
	var level := get_pending_choice_level()
	var tag := PerkManager.CAPSTONE_TAG if level == CAPSTONE_LEVEL else PerkManager.CHOICE_TAG
	var options := station_type.capstone_options if level == CAPSTONE_LEVEL else station_type.choice_options
	for i in options.size():
		ids.append("%s:%s:%d" % [type_id, tag, i])
	return ids


## The player's answer to the oldest waiting pick: keeps option_index (every option for a chef who
## takes every Station pick). Opens the next waiting pick.
func resolve_choice(option_index: int) -> void:
	if _pending_picks.is_empty():
		return
	var ids := get_pending_choice_perk_ids()
	var type_id := get_pending_choice_type()
	var level := get_pending_choice_level()
	_pending_picks.remove_at(0)
	var picks: Array = _progress_for(type_id).get("picks", [])
	if not picks.has(level):
		picks.append(level)
	_progress_for(type_id)["picks"] = picks
	var taken: Array[String] = []
	if GameManager.chef.takes_every_station_pick():
		taken = ids
	elif option_index >= 0 and option_index < ids.size():
		taken.append(ids[option_index])
	PerkManager.take(taken)
	choice_resolved.emit(type_id)
	if has_pending_choice():
		_request_choice()


## Queues the picks for CHOICE_LEVEL and CAPSTONE_LEVEL when a type's level crossed them.
func _queue_level_picks(type_id: String, before: int, after: int) -> void:
	if not LEVELING_ENABLED or after <= before:
		return
	var station_type := get_station_type_by_id(type_id)
	if station_type == null:
		return
	var picks: Array = _progress_for(type_id).get("picks", [])
	for level: int in [CHOICE_LEVEL, CAPSTONE_LEVEL]:
		if level <= before or level > after or picks.has(level) or _is_pick_pending(type_id, level):
			continue
		var options := station_type.capstone_options if level == CAPSTONE_LEVEL else station_type.choice_options
		if options.is_empty():
			continue
		_pending_picks.append({"type": type_id, "level": level})
		if _pending_picks.size() == 1:
			_request_choice()


func _is_pick_pending(type_id: String, level: int) -> bool:
	for pick: Dictionary in _pending_picks:
		if String(pick["type"]) == type_id and int(pick["level"]) == level:
			return true
	return false


## Shows the oldest waiting pick. Skipped presentation (headless, not the bot's real flow) takes the
## first option instead; the playtest bot answers station_choice_requested itself.
func _request_choice() -> void:
	if PlaytestContext.skip_presentation and not PlaytestContext.playtest_real_day_flow:
		resolve_choice(0)
		return
	EventBus.station_choice_requested.emit(get_pending_choice_type(), get_pending_choice_level())


## Sandbox: opens the level pick for a random Station type at a random pick level (3 or 6),
## whatever the real levels are. Does nothing while a pick is already waiting.
func debug_open_random_pick() -> void:
	if has_pending_choice():
		return
	var candidates: Array[Dictionary] = []
	for station_type: StationType in get_station_types():
		if not station_type.choice_options.is_empty():
			candidates.append({"type": station_type.id, "level": CHOICE_LEVEL})
		if not station_type.capstone_options.is_empty():
			candidates.append({"type": station_type.id, "level": CAPSTONE_LEVEL})
	if candidates.is_empty():
		return
	_pending_picks.append(candidates.pick_random())
	EventBus.station_choice_requested.emit(get_pending_choice_type(), get_pending_choice_level())


## Re-opens a pick that was waiting when the run was saved.
func restore_pending_choice_after_load() -> void:
	if has_pending_choice():
		_request_choice()

#endregion --- Level 3 and level 6 picks ---


#region --- Save ---

func run_state_key() -> String:
	return "stations"


func capture_run_state() -> Dictionary:
	var stations: Array = []
	for station: Station in _stations:
		stations.append(station.to_dict())
	return {
		"stations": stations,
		"type_progress": _type_progress.duplicate(true),
		"pending_picks": _pending_picks.duplicate(true),
	}


func apply_run_state(state: Dictionary) -> void:
	_reset_stations()
	var saved: Array = state.get("stations", [])
	for i in mini(saved.size(), _stations.size()):
		var entry: Dictionary = saved[i]
		var station := _stations[i]
		var type_id := String(entry.get("type_id", ""))
		station.type = _types_by_id.get(type_id) as StationType
		station.served = int(entry.get("served", 0))
		station.level = maxi(int(entry.get("level", START_LEVEL)), START_LEVEL)
		var saved_state: Variant = entry.get("state", {})
		station.state = (saved_state as Dictionary).duplicate(true) if saved_state is Dictionary else {}
		station.meal_slot_locked = bool(entry.get("meal_slot_locked", false))
		station.setup_met = bool(entry.get("setup_met", true))
	_type_progress.clear()
	var progress: Variant = state.get("type_progress", {})
	if progress is Dictionary:
		for type_id: Variant in progress:
			var entry: Variant = progress[type_id]
			if entry is Dictionary:
				var picks: Array = []
				for level: Variant in (entry as Dictionary).get("picks", []):
					picks.append(int(level))
				_type_progress[String(type_id)] = {
					"served": int((entry as Dictionary).get("served", 0)),
					"bonus": int((entry as Dictionary).get("bonus", 0)),
					"picks": picks,
				}
	_pending_picks.clear()
	var pending: Variant = state.get("pending_picks", [])
	if pending is Array:
		for pick: Variant in pending:
			if pick is Dictionary:
				_pending_picks.append({
					"type": String((pick as Dictionary).get("type", "")),
					"level": int((pick as Dictionary).get("level", 0)),
				})
	if saved.is_empty():
		_roll_meal_slot_locks()
	_emit_all_changed()


#endregion --- Save ---


func _station(segment_index: int) -> Station:
	if segment_index < 0 or segment_index >= _stations.size():
		return null
	return _stations[segment_index]


func _emit_all_changed() -> void:
	for i in _stations.size():
		EventBus.station_state_changed.emit(i)
