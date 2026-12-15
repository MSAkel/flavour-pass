class_name BoardQuery
extends RefCounted

## Indexed lookups for seated cards, fire order, adjacency, and QueryScope.
## Board owns the live tiles. This object answers "which cards sit where" without
## walking the whole board on every card effect.

## How strictly a seated card must qualify before a query returns it.
enum SeatFilter {
	## Any occupant, including inactive cards.
	SEATED,
	## Occupant that can fire from its own fire-order slot.
	ACTIVE,
	## Occupant another card may queue or target this Hour.
	TRIGGERABLE,
	## Occupant that is not disabled or blocked, on any Station, cooking or not. For cards that read
	## their neighbours rather than fire them.
	PRESENT,
}

var _map: Board
## TileCard instance to the cell currently seating it.
var _cell_by_card: Dictionary = {}
## Board cell to its fire-order index.
var _trigger_index_by_coords: Dictionary = {}
## Every live cell in fire order. Stable until the board is regenerated.
var _cells_in_order: Array[BoardCell] = []
## Vector2i to the up-to-four orthogonal neighbor tiles that exist on this board.
var _neighbors_by_coords: Dictionary = {}
## Vector2i to true when at least one neighbor direction leaves the board.
var _edge_by_coords: Dictionary = {}
## Per-station cell lists in fire order, aligned with BoardLayout.build_segments().
var _cells_by_segment: Array = []
## Kitchenware statuses that depend on board position (Seasoned, Blended, Passed). Rebuilt by
## refresh_kitchenware_prep whenever a seat changes. Station index to Ingredients passed down into it.
var _passed_into_segment: Dictionary = {}
## Cards currently holding lent kinds or statuses, so the next refresh can clear them.
var _prepped_cards: Array[TileCard] = []
var _refreshing_prep := false


func setup(map: Board) -> void:
	_map = map


## Drops every cache. Call when map_data itself is being thrown away.
func clear() -> void:
	_clear_kitchenware_prep()
	_cell_by_card.clear()
	_trigger_index_by_coords.clear()
	_cells_in_order.clear()
	_neighbors_by_coords.clear()
	_edge_by_coords.clear()
	_cells_by_segment.clear()


## Rebuilds fire-order, adjacency, and occupancy from the current map_data.
func rebuild_spatial_index() -> void:
	clear()
	if _map == null:
		return

	for coords: Vector2i in _map.get_coords_in_trigger_order():
		var cell: BoardCell = _map.map_data.get(coords)
		if cell == null:
			continue
		_trigger_index_by_coords[coords] = _cells_in_order.size()
		_cells_in_order.append(cell)
		_cache_neighbors(cell)

	for segment: Array in _map.build_segments():
		var cells: Array[BoardCell] = []
		for coords: Vector2i in segment:
			var cell: BoardCell = _map.map_data.get(coords)
			if cell != null:
				cells.append(cell)
		_cells_by_segment.append(cells)

	_rebuild_occupancy_from_map()


## Keeps the card-to-cell index in sync when a seat is filled or cleared.
func set_occupancy(cell: BoardCell, previous: TileCard, current: TileCard) -> void:
	if previous != null:
		_cell_by_card.erase(previous)
	if current != null and cell != null:
		_cell_by_card[current] = cell
	refresh_kitchenware_prep()


func get_cell_for_card(card: TileCard) -> BoardCell:
	if card == null:
		return null
	var cell: BoardCell = _cell_by_card.get(card)
	if cell != null and cell.active_tile_card == card:
		return cell
	_rebuild_occupancy_from_map()
	cell = _cell_by_card.get(card)
	if cell != null and cell.active_tile_card == card:
		return cell
	return null


func trigger_index(cell: BoardCell) -> int:
	if cell == null:
		return -1
	return int(_trigger_index_by_coords.get(cell.coordinates, -1))


func cells_in_trigger_order() -> Array[BoardCell]:
	var cells: Array[BoardCell] = []
	cells.assign(_cells_in_order)
	return cells


func adjacent_cells(coords: Vector2i) -> Array[BoardCell]:
	var stored: Variant = _neighbors_by_coords.get(coords)
	if stored is Array:
		var cells: Array[BoardCell] = []
		cells.assign(stored)
		return cells
	var empty: Array[BoardCell] = []
	return empty


func is_edge_tile(coords: Vector2i) -> bool:
	return bool(_edge_by_coords.get(coords, false))


func cells_in_segment(segment_index: int) -> Array[BoardCell]:
	if segment_index < 0 or segment_index >= _cells_by_segment.size():
		var empty: Array[BoardCell] = []
		return empty
	var cells: Array[BoardCell] = []
	cells.assign(_cells_by_segment[segment_index])
	return cells


## Occupied cells in dictionary order. Use cells_in_trigger_order when order matters.
func occupied_cells() -> Array[BoardCell]:
	var cells: Array[BoardCell] = []
	for cell: BoardCell in _cell_by_card.values():
		if cell != null:
			cells.append(cell)
	return cells


func card_on_cell(
	cell: BoardCell,
	filter_type: Variant = null,
	seat_filter: SeatFilter = SeatFilter.TRIGGERABLE
) -> TileCard:
	if cell == null or cell.active_tile_card == null:
		return null
	match seat_filter:
		SeatFilter.ACTIVE:
			if not _map.is_tile_card_active(cell):
				return null
		SeatFilter.TRIGGERABLE:
			if not _map.is_tile_card_triggerable(cell):
				return null
		SeatFilter.PRESENT:
			if not _map.is_tile_card_present(cell):
				return null
		_:
			pass
	if filter_type != null and not TileCard.matches_type_filter(cell.active_tile_card.type, filter_type):
		return null
	return cell.active_tile_card


func cards_from_cells(
	cells: Array,
	filter_type: Variant = null,
	seat_filter: SeatFilter = SeatFilter.TRIGGERABLE
) -> Array[TileCard]:
	var result: Array[TileCard] = []
	for cell: BoardCell in cells:
		var card := card_on_cell(cell, filter_type, seat_filter)
		if card != null:
			result.append(card)
	return result


func placed_cards(filter_type: Variant = null) -> Array[TileCard]:
	return cards_from_cells(_cells_in_order, filter_type)


func adjacent_cards(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	if tile == null:
		return []
	return cards_from_cells(adjacent_cells(tile.coordinates), filter_type)


## Neighbours that count as there whichever Station cooks (SeatFilter.PRESENT): Ingredient kind
## rules and the Seasoning bonus read these, so a card next to another Station still sees it.
func adjacent_present_cards(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	if tile == null:
		return []
	return cards_from_cells(adjacent_cells(tile.coordinates), filter_type, SeatFilter.PRESENT)


## Adjacent cells that fire after tile, earliest-first.
func following_adjacent_cells(tile: BoardCell) -> Array[BoardCell]:
	var result: Array[BoardCell] = []
	var self_index := trigger_index(tile)
	if self_index < 0:
		return result
	for cell: BoardCell in adjacent_cells(tile.coordinates):
		if trigger_index(cell) > self_index:
			result.append(cell)
	result.sort_custom(func(a: BoardCell, b: BoardCell) -> bool:
		return trigger_index(a) < trigger_index(b)
	)
	return result


func following_adjacent_cards(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	return cards_from_cells(following_adjacent_cells(tile), filter_type)


func cards_on_segment(segment_index: int, filter_type: Variant = null) -> Array[TileCard]:
	return cards_from_cells(cells_in_segment(segment_index), filter_type)


func cards_on_same_segment(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	if tile == null or _map == null:
		return []
	return cards_on_segment(_map.get_segment_index(tile.coordinates), filter_type)


func cards_relative_to_trigger_order(
	tile: BoardCell,
	count: int,
	previous: bool,
	filter_type: Variant = null
) -> Array[TileCard]:
	var result: Array[TileCard] = []
	var current_index := trigger_index(tile)
	if current_index < 0 or count <= 0:
		return result

	var start := current_index - 1 if previous else current_index + 1
	var end := -1 if previous else _cells_in_order.size()
	var step := -1 if previous else 1
	for i in range(start, end, step):
		# Fire-order walks use ACTIVE so Overdrive still occupies its own slot.
		var card := card_on_cell(_cells_in_order[i], filter_type, SeatFilter.ACTIVE)
		if card == null:
			continue
		result.append(card)
		if result.size() >= count:
			break
	return result


func cards_in_scope(
	tile: BoardCell,
	scope: TileCard.QueryScope,
	filter_type: Variant = null
) -> Array[TileCard]:
	if tile == null or _map == null:
		return []
	match scope:
		TileCard.QueryScope.ADJACENT:
			return adjacent_cards(tile, filter_type)
		TileCard.QueryScope.FOLLOWING_ADJACENT:
			return following_adjacent_cards(tile, filter_type)
		TileCard.QueryScope.FOLLOWING_SAME_SEGMENT:
			return _cards_on_same_segment_as(following_adjacent_cards(tile, filter_type), tile)
		TileCard.QueryScope.SAME_SEGMENT:
			return cards_on_same_segment(tile, filter_type)
		TileCard.QueryScope.PLACED:
			return placed_cards(filter_type)
		_:
			return []


func cards_by_kind(
	tile: BoardCell,
	filter_kind: Variant,
	scope: TileCard.QueryScope
) -> Array[TileCard]:
	var result: Array[TileCard] = []
	for card: TileCard in cards_in_scope(tile, scope):
		if TileCard.matches_kind_filter(card, filter_kind):
			result.append(card)
	return result


func coords_for_cards(cards: Array[TileCard]) -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for card: TileCard in cards:
		var cell := get_cell_for_card(card)
		if cell != null:
			coords.append(cell.coordinates)
	return coords


func _cards_on_same_segment_as(cards: Array[TileCard], tile: BoardCell) -> Array[TileCard]:
	if tile == null or _map == null:
		return []
	var segment_index := _map.get_segment_index(tile.coordinates)
	var result: Array[TileCard] = []
	for card: TileCard in cards:
		var cell := get_cell_for_card(card)
		if cell == null:
			continue
		if _map.get_segment_index(cell.coordinates) != segment_index:
			continue
		result.append(card)
	return result


func _cache_neighbors(cell: BoardCell) -> void:
	var neighbors: Array[BoardCell] = []
	var is_edge := false
	for direction in BoardLayout.NEIGHBORS:
		var neighbor_coords: Vector2i = _map.base_layer.get_neighbor_cell(cell.coordinates, direction)
		if _map.map_data.has(neighbor_coords):
			neighbors.append(_map.map_data[neighbor_coords])
		else:
			is_edge = true
	_neighbors_by_coords[cell.coordinates] = neighbors
	_edge_by_coords[cell.coordinates] = is_edge


func _rebuild_occupancy_from_map() -> void:
	_cell_by_card.clear()
	if _map == null:
		return
	for cell: BoardCell in _map.map_data.values():
		if cell.active_tile_card != null:
			_cell_by_card[cell.active_tile_card] = cell
	refresh_kitchenware_prep()


#region --- Kitchenware statuses ---
## Re-applies every seated Kitchenware's board status (Seasoned, Blended, Passed) in fire order.
## These depend only on where cards sit, so recipes and chips see them before the Hour starts.
func refresh_kitchenware_prep() -> void:
	if _refreshing_prep or _map == null:
		return
	_refreshing_prep = true
	_clear_kitchenware_prep()
	for cell: BoardCell in _cells_in_order:
		var card := cell.active_tile_card
		if card != null and card.type == TileCard.TileCardType.KITCHENWARE:
			card.apply_board_prep(cell, self)
	_refreshing_prep = false


func _clear_kitchenware_prep() -> void:
	for card: TileCard in _prepped_cards:
		card.clear_prep_state()
	_prepped_cards.clear()
	_passed_into_segment.clear()


## Kitchenware calls this for each card it lends a kind or status to, so the next refresh clears it.
func mark_prepped(card: TileCard) -> void:
	if card != null and card not in _prepped_cards:
		_prepped_cards.append(card)


## Records an Ingredient passed from its station to the next one down. Returns false when its
## station is the bottom one.
func pass_card_down(from_tile: BoardCell, card: TileCard) -> bool:
	if from_tile == null or card == null or _map == null:
		return false
	var target := _map.get_segment_index(from_tile.coordinates) + 1
	if target <= 0 or target >= _map.get_segment_count():
		return false
	var passed: Array = _passed_into_segment.get(target, [])
	if card not in passed:
		passed.append(card)
	_passed_into_segment[target] = passed
	card.add_prep_status(KitchenwarePrep.STATUS_PASSED)
	mark_prepped(card)
	return true


## Ingredients passed down into this station by a Cutting Board on the station above.
func passed_into_segment(segment_index: int) -> Array[TileCard]:
	var result: Array[TileCard] = []
	for card: TileCard in _passed_into_segment.get(segment_index, []):
		result.append(card)
	return result


## The next count Ingredients after tile in fire order, on tile's own station only.
func next_ingredients_on_station(tile: BoardCell, count: int) -> Array[TileCard]:
	var result: Array[TileCard] = []
	var index := trigger_index(tile)
	if index < 0 or count <= 0 or _map == null:
		return result
	var segment := _map.get_segment_index(tile.coordinates)
	for i in range(index + 1, _cells_in_order.size()):
		var cell := _cells_in_order[i]
		if _map.get_segment_index(cell.coordinates) != segment:
			break
		var card := cell.active_tile_card
		if card == null or card.type != TileCard.TileCardType.INGREDIENT:
			continue
		result.append(card)
		if result.size() >= count:
			break
	return result


## The nearest count Ingredients before tile in fire order, on tile's own station only, closest first.
func previous_ingredients_on_station(tile: BoardCell, count: int) -> Array[TileCard]:
	var result: Array[TileCard] = []
	var index := trigger_index(tile)
	if index < 0 or count <= 0 or _map == null:
		return result
	var segment := _map.get_segment_index(tile.coordinates)
	for i in range(index - 1, -1, -1):
		var cell := _cells_in_order[i]
		if _map.get_segment_index(cell.coordinates) != segment:
			break
		var card := cell.active_tile_card
		if card == null or card.type != TileCard.TileCardType.INGREDIENT:
			continue
		result.append(card)
		if result.size() >= count:
			break
	return result
#endregion --- Kitchenware statuses ---
