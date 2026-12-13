extends RunStateOwner

## The Night (Fresh Board Each Day, design: the "Agreed plan" tab of the project doc "Fresh Board
## Each Day"): after the Day's last cook the player picks which board cards to lock, and confirming
## the Night clears every other card off the board. Locked cards stay on the board for the next Day.
## Locks are picked again every Night (the ones still on the board start picked).
##
## The lock limit is START_LOCK_LIMIT on Night 1 and grows by LOCKS_PER_NIGHT each Night through
## LAST_LOCK_GAIN_DAY; after that only perks add locks (bonus_locks). All numbers untuned.

signal locks_changed
signal upgrade_changed
signal mode_changed

## What a click on a board card does at the Night (the Night panel's mode buttons). UI state.
enum Mode { LOCK, UPGRADE }

const START_LOCK_LIMIT := 1
const LOCKS_PER_NIGHT := 1
## The last Day whose Night still gains a lock.
const LAST_LOCK_GAIN_DAY := 12

## Locks from perks, on top of the Night curve.
var bonus_locks := 0
## Board spots holding a locked card, in the order they were locked.
var locked_coords: Array[Vector2i] = []
## Tonight's upgrade: the board spot whose card turns premium when the Night is confirmed, or
## NO_UPGRADE. One a Night (UPGRADES_PER_NIGHT).
var upgrade_coords := NO_UPGRADE
var mode := Mode.LOCK
## Free Station levels left to assign tonight (StationManager.FREE_LEVELS_PER_NIGHT each Night).
var free_levels_left := StationManager.FREE_LEVELS_PER_NIGHT

const NO_UPGRADE := Vector2i(-1, -1)
const UPGRADES_PER_NIGHT := 1


func reset_for_new_run() -> void:
	bonus_locks = 0
	locked_coords.clear()
	upgrade_coords = NO_UPGRADE
	mode = Mode.LOCK
	free_levels_left = StationManager.FREE_LEVELS_PER_NIGHT
	locks_changed.emit()
	upgrade_changed.emit()
	MealManager.reset_for_new_run()


## Locks allowed tonight (the Night that ends the current Day).
func lock_limit() -> int:
	var nights := mini(GameManager.current_round, LAST_LOCK_GAIN_DAY) - 1
	return START_LOCK_LIMIT + LOCKS_PER_NIGHT * maxi(0, nights) + bonus_locks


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
		var cell: BoardCell = (board.map_data.get(coords) as BoardCell) if board != null else null
		if cell != null and cell.active_tile_card != null:
			kept.append(coords)
	locked_coords = kept
	mode = Mode.LOCK
	_refresh_badges(board)
	locks_changed.emit()
	upgrade_changed.emit()
	mode_changed.emit()


## Locks or unlocks the card on a spot. False when the spot is empty or no lock is left.
func toggle_lock(board: Board, coords: Vector2i) -> bool:
	if is_locked(coords):
		locked_coords.erase(coords)
	else:
		var cell: BoardCell = (board.map_data.get(coords) as BoardCell) if board != null else null
		if cell == null or cell.active_tile_card == null or locks_left() <= 0:
			return false
		locked_coords.append(coords)
	_refresh_badges(board)
	locks_changed.emit()
	return true


func set_mode(new_mode: Mode) -> void:
	mode = new_mode
	mode_changed.emit()


## True when the card on cell can take tonight's upgrade: a regular Ingredient or Kitchenware.
static func can_upgrade(cell: BoardCell) -> bool:
	if cell == null or cell.active_tile_card == null:
		return false
	var card := cell.active_tile_card
	return not (card is MealCard) and not card.is_premium()


## Picks (or, on the same spot, drops) tonight's upgrade. False when the card can't take it.
func toggle_upgrade(board: Board, coords: Vector2i) -> bool:
	if upgrade_coords == coords:
		upgrade_coords = NO_UPGRADE
	else:
		var cell: BoardCell = (board.map_data.get(coords) as BoardCell) if board != null else null
		if not can_upgrade(cell):
			return false
		upgrade_coords = coords
	_refresh_badges(board)
	upgrade_changed.emit()
	return true


## A click on a board card at the Night, by mode.
func click_card(board: Board, coords: Vector2i) -> bool:
	if mode == Mode.UPGRADE:
		return toggle_upgrade(board, coords)
	return toggle_lock(board, coords)


## Spends one of tonight's free levels on the type of the Station on row segment_index.
func assign_free_level(segment_index: int) -> bool:
	var type_id := StationManager.get_station_type_id(segment_index)
	if free_levels_left <= 0 or type_id.is_empty():
		return false
	free_levels_left -= 1
	StationManager.add_free_level(type_id)
	locks_changed.emit()
	return true


## Drops the lock on a spot whose card left another way (Prep Meal moves, selling a Meal).
func forget_lock(coords: Vector2i) -> void:
	if locked_coords.has(coords):
		locked_coords.erase(coords)
		locks_changed.emit()


## Sets every lock at once (the bots, debug tools). Spots past the limit or without a card are dropped.
func set_locks(board: Board, coords_list: Array[Vector2i]) -> void:
	locked_coords.clear()
	for coords: Vector2i in coords_list:
		if locked_coords.size() >= lock_limit() or locked_coords.has(coords):
			continue
		var cell: BoardCell = (board.map_data.get(coords) as BoardCell) if board != null else null
		if cell != null and cell.active_tile_card != null:
			locked_coords.append(coords)
	_refresh_badges(board)
	locks_changed.emit()


## Confirming the Night: every card not locked leaves the board. Its deck card is already in the
## deck's piles, so the next Day's reshuffle takes it back. Returns the board card UIs that left,
## detached and still alive, for the board-clear animation to fly and free (or freed here when
## presentation is skipped). The logical reset never waits on that animation.
func clear_board(board: Board) -> Array[CardIconUI]:
	var flying: Array[CardIconUI] = []
	if board == null:
		return flying
	# Tonight's upgrade lands first: premium belongs to the card id, so it outlasts the clear.
	var upgraded := board.map_data.get(upgrade_coords) as BoardCell
	if upgraded != null and can_upgrade(upgraded):
		CondimentBoardEffects.make_premium_at(upgraded)
	upgrade_coords = NO_UPGRADE
	# Free levels not given tonight are lost; the next Night brings new ones.
	free_levels_left = StationManager.FREE_LEVELS_PER_NIGHT
	for cell: BoardCell in board.get_all_cells_with_cards():
		if is_locked(cell.coordinates):
			continue
		var card_ui := cell.detach_tile_card()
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
	board.refresh_board_output_chips()
	StationManager.evaluate_station_types()
	locks_changed.emit()
	return flying


func _refresh_badges(board: Board) -> void:
	if board == null or PlaytestContext.skip_presentation:
		return
	for cell: BoardCell in board.get_all_cells_with_cards():
		if cell.card_icon_ui != null:
			cell.card_icon_ui.set_locked(is_locked(cell.coordinates) and RoundFlow.is_in_night())
			cell.card_icon_ui.set_upgrade_preview(cell.coordinates == upgrade_coords and RoundFlow.is_in_night())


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
			cell.card_icon_ui.set_upgrade_preview(false)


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
		"upgrade": [upgrade_coords.x, upgrade_coords.y],
		"free_levels_left": free_levels_left,
	}


func apply_run_state(state: Dictionary) -> void:
	bonus_locks = int(state.get("bonus_locks", 0))
	locked_coords.clear()
	for entry: Variant in state.get("locked", []):
		var pair: Array = entry
		if pair.size() == 2:
			locked_coords.append(Vector2i(int(pair[0]), int(pair[1])))
	var upgrade: Array = state.get("upgrade", [-1, -1])
	upgrade_coords = Vector2i(int(upgrade[0]), int(upgrade[1])) if upgrade.size() == 2 else NO_UPGRADE
	free_levels_left = int(state.get("free_levels_left", StationManager.FREE_LEVELS_PER_NIGHT))
	locks_changed.emit()
	upgrade_changed.emit()

#endregion
