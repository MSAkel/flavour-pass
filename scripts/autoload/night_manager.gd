extends RunStateOwner

## The Night (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc "Fresh Board
## Each Day"): after the Day's last cook the player picks which board cards to lock, and confirming
## the Night clears every other card off the board, back into the draw pile. Locked cards stay on the
## board for the next Day and out of the deck (a board card is the only copy of that card).
## Locks are picked again every Night (the ones still on the board start picked). Meals can't be
## locked: they stay on their slots anyway (Prep moves, removes and replaces them).
##
## The lock limit is START_LOCK_LIMIT on Night 1 and grows by EARLY_LOCKS_PER_NIGHT each Night through
## Day EARLY_LOCK_LAST_DAY, then by LOCKS_PER_NIGHT each Night through LAST_LOCK_GAIN_DAY (2, 4, 6, 8,
## 9, 10, 11, 12); after that only perks add locks (bonus_locks). User, Dec 21 2026.

signal locks_changed

const START_LOCK_LIMIT := 2
const EARLY_LOCKS_PER_NIGHT := 2
## The last Day whose Night gains EARLY_LOCKS_PER_NIGHT.
const EARLY_LOCK_LAST_DAY := 4
const LOCKS_PER_NIGHT := 1
## The last Day whose Night still gains a lock.
const LAST_LOCK_GAIN_DAY := 8

## Locks from perks, on top of the Night curve.
var bonus_locks := 0
## Board spots holding a locked card, in the order they were locked.
var locked_coords: Array[Vector2i] = []
## Locks the last confirmed Night left unused (0 before the first Night). Spare Key reads it.
var unused_locks := 0
## Free Station levels left to assign tonight (StationManager.FREE_LEVELS_PER_NIGHT each Night).
var free_levels_left := StationManager.FREE_LEVELS_PER_NIGHT
## Station type ids that took a free level tonight. Each type takes at most
## StationManager.FREE_LEVELS_PER_STATION_PER_NIGHT a Night (perks such as Promotion are not capped).
var leveled_types_tonight: Array[String] = []

const NO_SPOT := Vector2i(-1, -1)


func reset_for_new_run() -> void:
	bonus_locks = 0
	locked_coords.clear()
	unused_locks = 0
	free_levels_left = StationManager.FREE_LEVELS_PER_NIGHT
	leveled_types_tonight.clear()
	locks_changed.emit()
	MealManager.reset_for_new_run()


## Locks allowed tonight (the Night that ends the current Day).
func lock_limit() -> int:
	var day := mini(GameManager.current_round, LAST_LOCK_GAIN_DAY)
	var early_nights := clampi(mini(day, EARLY_LOCK_LAST_DAY) - 1, 0, EARLY_LOCK_LAST_DAY)
	var late_nights := maxi(0, day - EARLY_LOCK_LAST_DAY)
	return START_LOCK_LIMIT + EARLY_LOCKS_PER_NIGHT * early_nights + LOCKS_PER_NIGHT * late_nights + bonus_locks


func locks_left() -> int:
	return maxi(0, lock_limit() - locked_coords.size())


func is_locked(coords: Vector2i) -> bool:
	return locked_coords.has(coords)


## The Night opened: last Night's locks that still hold a card start picked, within tonight's limit.
func on_night_started(board: Board) -> void:
	var kept: Array[Vector2i] = []
	for coords: Vector2i in locked_coords:
		if kept.size() >= lock_limit():
			break
		if can_lock(_cell_at(board, coords)):
			kept.append(coords)
	locked_coords = kept
	_refresh_badges(board)
	locks_changed.emit()


## True when the card on cell can be locked: any card but a Meal (Meals stay on the board anyway).
static func can_lock(cell: BoardCell) -> bool:
	return cell != null and cell.active_tile_card != null and not (cell.active_tile_card is MealCard)


## Locks or unlocks the card on a spot. False when the card can't be locked or no lock is left.
func toggle_lock(board: Board, coords: Vector2i) -> bool:
	if is_locked(coords):
		locked_coords.erase(coords)
	else:
		if not can_lock(_cell_at(board, coords)) or locks_left() <= 0:
			return false
		locked_coords.append(coords)
	_refresh_badges(board)
	locks_changed.emit()
	return true


## True when the Station on row segment_index can take one of tonight's free levels: a level is
## left, the row has a type and that type has not taken its share tonight.
func can_take_free_level(segment_index: int) -> bool:
	var type_id := StationManager.get_station_type_id(segment_index)
	return free_levels_left > 0 and not type_id.is_empty() \
		and leveled_types_tonight.count(type_id) < StationManager.FREE_LEVELS_PER_STATION_PER_NIGHT


## Spends one of tonight's free levels on the type of the Station on row segment_index. False when
## that Station can't take one (can_take_free_level).
func assign_free_level(segment_index: int) -> bool:
	if not can_take_free_level(segment_index):
		return false
	var type_id := StationManager.get_station_type_id(segment_index)
	free_levels_left -= 1
	leveled_types_tonight.append(type_id)
	StationManager.add_free_level(type_id)
	locks_changed.emit()
	return true


## Drops the lock on a spot whose card left another way (a card replaced or destroyed).
func forget_lock(coords: Vector2i) -> void:
	if locked_coords.has(coords):
		locked_coords.erase(coords)
		locks_changed.emit()


## Sets every lock at once (the bots, debug tools). Spots past the limit, without a card or holding a
## Meal are dropped.
func set_locks(board: Board, coords_list: Array[Vector2i]) -> void:
	locked_coords.clear()
	for coords: Vector2i in coords_list:
		if locked_coords.size() >= lock_limit() or locked_coords.has(coords):
			continue
		if can_lock(_cell_at(board, coords)):
			locked_coords.append(coords)
	_refresh_badges(board)
	locks_changed.emit()


## Confirming the Night: every card not locked leaves the board, except Meals, which stay on their
## slots (they are owned, not in the deck). A leaving card goes back into the draw pile, upgraded kept
## (DeckManager.return_from_board). Returns the board card UIs that left,
## detached and still alive, for the board-clear animation to fly and free (or freed here when
## presentation is skipped). The logical reset never waits on that animation.
func clear_board(board: Board) -> Array[CardIconUI]:
	var flying: Array[CardIconUI] = []
	if board == null:
		return flying
	# Free levels not given tonight are lost; the next Night brings new ones.
	free_levels_left = StationManager.FREE_LEVELS_PER_NIGHT
	leveled_types_tonight.clear()
	for cell: BoardCell in board.get_all_cells_with_cards():
		if cell.active_tile_card is MealCard:
			(cell.active_tile_card as MealCard).on_night_passed()
			continue
		if is_locked(cell.coordinates):
			continue
		var leaving := cell.active_tile_card
		var card_ui := cell.detach_tile_card()
		DeckManager.return_from_board(leaving, DeckManager.Destination.SHUFFLE)
		if card_ui == null:
			continue
		if PlaytestContext.skip_presentation:
			card_ui.queue_free()
		else:
			flying.append(card_ui)
	# Locked spots that lost their card some other way stop counting.
	var still_locked: Array[Vector2i] = []
	for coords: Vector2i in locked_coords:
		var cell := board.map_data.get(coords) as BoardCell
		if cell != null and cell.active_tile_card != null:
			still_locked.append(coords)
	locked_coords = still_locked
	unused_locks = locks_left()
	board.refresh_board_output_chips()
	StationManager.evaluate_station_types()
	locks_changed.emit()
	return flying


func _cell_at(board: Board, coords: Vector2i) -> BoardCell:
	return (board.map_data.get(coords) as BoardCell) if board != null else null


func _refresh_badges(board: Board) -> void:
	refresh_badges(board)


## Lock badges show at the Night and through Prep, so the player sees which cards stay put. A locked
## card upgraded by a merge this Prep hides its badge until the merge is undone.
func refresh_badges(board: Board) -> void:
	if board == null or PlaytestContext.skip_presentation:
		return
	var showing := RoundFlow.is_in_night() or RoundFlow.is_in_prep()
	for cell: BoardCell in board.get_all_cells_with_cards():
		if cell.card_icon_ui != null:
			var merged := cell.active_tile_card != null and cell.active_tile_card.merged_in_prep
			cell.card_icon_ui.set_locked(showing and is_locked(cell.coordinates) and not merged)


## The UIs of the locked cards still on the board (the board-clear animation flashes them).
func kept_card_uis(board: Board) -> Array[CardIconUI]:
	var kept: Array[CardIconUI] = []
	if board == null or PlaytestContext.skip_presentation:
		return kept
	for coords: Vector2i in locked_coords:
		var cell := board.map_data.get(coords) as BoardCell
		if cell != null and cell.card_icon_ui != null:
			kept.append(cell.card_icon_ui)
	return kept


## Hides every lock badge (the Day started). Locks still count at the next Night.
func hide_badges(board: Board) -> void:
	if board == null or PlaytestContext.skip_presentation:
		return
	for cell: BoardCell in board.get_all_cells_with_cards():
		if cell.card_icon_ui != null:
			cell.card_icon_ui.set_locked(false)


#region Run save

func run_state_key() -> String:
	return "night"


## Reads board spots, so it restores after the map.
func restores_after_map() -> bool:
	return true


func capture_run_state() -> Dictionary:
	var coords: Array = []
	for spot: Vector2i in locked_coords:
		coords.append([spot.x, spot.y])
	return {
		"bonus_locks": bonus_locks,
		"locked": coords,
		"unused_locks": unused_locks,
		"free_levels_left": free_levels_left,
		"leveled_types_tonight": leveled_types_tonight.duplicate(),
	}


func apply_run_state(state: Dictionary) -> void:
	bonus_locks = int(state.get("bonus_locks", 0))
	locked_coords.clear()
	for entry: Variant in state.get("locked", []):
		var pair: Array = entry
		if pair.size() == 2:
			locked_coords.append(Vector2i(int(pair[0]), int(pair[1])))
	unused_locks = int(state.get("unused_locks", 0))
	free_levels_left = int(state.get("free_levels_left", StationManager.FREE_LEVELS_PER_NIGHT))
	leveled_types_tonight.clear()
	for type_id: Variant in state.get("leveled_types_tonight", []):
		leveled_types_tonight.append(String(type_id))
	locks_changed.emit()

#endregion
