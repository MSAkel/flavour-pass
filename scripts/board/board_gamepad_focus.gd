class_name BoardGamepadFocus
extends RefCounted

## Controller focus on the board: which cell the pad points at and how D-pad moves walk the rows.
## Board keeps the public get/set/ensure/clear/move/inspect_gamepad_focus methods and forwards here.

var focus_cell: Vector2i = Vector2i(-1, -1)

var _map: Board
var _layout: BoardLayout


func setup(map: Board, layout: BoardLayout) -> void:
	_map = map
	_layout = layout


func get_default_focus_cell() -> Vector2i:
	if _layout != null:
		return _layout.get_cell_center()
	return Vector2i.ZERO


func ensure_focus() -> void:
	if focus_cell != Vector2i(-1, -1) and _map.is_tile_interactable(focus_cell):
		_map._refresh_map_focus_overlays()
		return
	set_focus_cell(get_default_focus_cell())


func set_focus_cell(coords: Vector2i) -> void:
	if not _map.is_tile_interactable(coords):
		return
	if focus_cell == coords:
		return
	focus_cell = coords
	_map._refresh_map_focus_overlays()
	if _map.hover_ui != null and InputManager.is_using_gamepad():
		inspect_focus_tile()


func clear_focus() -> void:
	if focus_cell == Vector2i(-1, -1):
		return
	focus_cell = Vector2i(-1, -1)
	_map._refresh_map_focus_overlays()
	if _map.hover_ui != null:
		_map.hover_ui.hide_tile_panel()


## Moves controller focus. Horizontal input wraps across row ends onto the next row.
## Vertical input keeps the same board column lane across rows.
func move_focus(direction: Vector2) -> void:
	if direction == Vector2.ZERO:
		return
	ensure_focus()
	var rows: Array = _layout.get_spatial_rows()
	if rows.is_empty():
		return
	if absf(direction.x) > absf(direction.y):
		_move_focus_horizontal(int(signf(direction.x)), rows)
		return
	_move_focus_vertical(int(signf(direction.y)), rows)


func inspect_focus_tile() -> void:
	if _map.hover_ui == null:
		return
	var coords := focus_cell
	if not _map.is_tile_interactable(coords):
		_map.hover_ui.hide_tile_panel()
		return
	var cell: BoardCell = _map.map_data.get(coords)
	if cell == null or cell.active_tile_card == null:
		_map.hover_ui.hide_tile_panel()
		return
	_map.hover_ui.update_tile_panel_hover(coords, true)


func _find_row_col(rows: Array) -> Vector2i:
	for r in rows.size():
		var col: int = rows[r].find(focus_cell)
		if col >= 0:
			return Vector2i(r, col)
	return Vector2i(-1, -1)


## Negative lanes are counted from the right (-1 rightmost, -2 second from right).
## Non-negative lanes are left-based indices (0 leftmost, 1 second from left).
func _get_vertical_lane(col_index: int, row_size: int) -> int:
	if col_index <= 0:
		return 0
	if row_size > 2 and col_index == 1:
		return 1
	if col_index >= row_size - 1:
		return -1
	if row_size > 2 and col_index == row_size - 2:
		return -2
	return col_index


func _lane_to_col_index(lane: int, row_size: int) -> int:
	if row_size <= 0:
		return -1
	if lane < 0:
		return clampi(row_size + lane, 0, row_size - 1)
	return clampi(lane, 0, row_size - 1)


func _try_set_focus_from_row(row: Array, col_index: int) -> void:
	if col_index < 0 or col_index >= row.size():
		return
	var coords: Vector2i = row[col_index]
	if _map.is_tile_interactable(coords):
		set_focus_cell(coords)


func _move_focus_horizontal(step: int, rows: Array) -> void:
	var row_col := _find_row_col(rows)
	if row_col.x < 0:
		return
	var new_row := row_col.x
	var new_col := row_col.y + step
	if new_col >= rows[row_col.x].size():
		new_row += 1
		new_col = 0
	elif new_col < 0:
		new_row -= 1
		if new_row < 0:
			return
		new_col = rows[new_row].size() - 1
	if new_row < 0 or new_row >= rows.size():
		return
	_try_set_focus_from_row(rows[new_row], clampi(new_col, 0, rows[new_row].size() - 1))


func _move_focus_vertical(step: int, rows: Array) -> void:
	var row_col := _find_row_col(rows)
	if row_col.x < 0:
		return
	var new_row := row_col.x + step
	if new_row < 0 or new_row >= rows.size():
		return
	var lane := _get_vertical_lane(row_col.y, rows[row_col.x].size())
	_try_set_focus_from_row(rows[new_row], _lane_to_col_index(lane, rows[new_row].size()))
