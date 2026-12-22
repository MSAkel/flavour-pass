class_name BoardHoverUI
extends Node

## Tile inspect panel, occupied-card overlay, and hover process gating for Board.

const TILE_PANEL_HOVER_DELAY := 0.4
const LOCKED_MEAL_SLOT_TOOLTIP := "Requires station level %d"

var map: Board
var _tile_panel_hover_coords: Vector2i = Vector2i(-1, -1)
var _occupied_icon_hover_coords: Vector2i = Vector2i(-1, -1)
var _tile_panel_timer: Timer
# Locked Meal slot whose tooltip is showing, or (-1, -1).
var _locked_tooltip_coords: Vector2i = Vector2i(-1, -1)


func setup(tile_map: Board) -> void:
	map = tile_map
	_tile_panel_timer = Timer.new()
	_tile_panel_timer.one_shot = true
	_tile_panel_timer.wait_time = TILE_PANEL_HOVER_DELAY
	_tile_panel_timer.timeout.connect(_on_tile_panel_hover_timeout)
	add_child(_tile_panel_timer)
	map.tile_panel.hide()
	set_process(false)
	# Named method so EventBus drops this when HoverUI leaves the tree.
	EventBus.card_drag_started.connect(_on_card_drag_started_hide_tile_panel)
	EventBus.card_upgraded.connect(_on_card_upgraded)


func _process(_delta: float) -> void:
	# Re-anchor while visible so zoom or pan mid-hover stays lined up with the tile.
	if map.tile_panel.visible and _tile_panel_hover_coords != Vector2i(-1, -1):
		map.tile_panel.update_anchor(map.get_tile_screen_rect(_tile_panel_hover_coords))


## Start or refresh hover feedback for the tile under the cursor.
## immediate skips the hover delay. Placement drag uses this on occupied tiles.
func update_tile_panel_hover(map_coords: Vector2i, immediate: bool = false) -> void:
	if map.is_in_map(map_coords) and StationManager.is_meal_slot_locked(map_coords):
		_hide_card_panel()
		_show_locked_slot_tooltip(map_coords)
		return
	_hide_locked_slot_tooltip()
	if not map.is_in_map(map_coords) or not map.is_tile_interactable(map_coords):
		_hide_card_panel()
		return

	var cell: BoardCell = map.map_data[map_coords]

	# Empty tiles have nothing for the panel. Segment role tints come from selection hover.
	if cell.active_tile_card == null:
		hide_tile_panel()
		return

	if map_coords == _tile_panel_hover_coords:
		if map.tile_panel.visible:
			map.tile_panel.update_anchor(map.get_tile_screen_rect(map_coords))
		elif immediate:
			_show_tile_panel_at_hover_coords()
		return

	_tile_panel_hover_coords = map_coords
	# Placement drag still shows the inspect panel. Skip the icon pop so recipe dim stays on.
	if map.card_placement_handler == null or not map.card_placement_handler.is_card_selected:
		_set_occupied_icon_hover(map_coords)
	_update_occupied_inspect_overlay(cell)
	map.tile_panel.hide()
	_set_panel_process(false)
	if immediate:
		_tile_panel_timer.stop()
		_show_tile_panel_at_hover_coords()
	else:
		_tile_panel_timer.start()


func hide_tile_panel() -> void:
	_hide_locked_slot_tooltip()
	_hide_card_panel()


func _hide_card_panel() -> void:
	_tile_panel_hover_coords = Vector2i(-1, -1)
	_clear_occupied_icon_hover()
	_tile_panel_timer.stop()
	map.tile_panel.hide()
	_set_panel_process(false)
	_clear_occupied_inspect_overlay()


## Re-stamp inspect overlays after a condiment lands without waiting for mouse motion.
func refresh_current_hover() -> void:
	if _tile_panel_hover_coords == Vector2i(-1, -1):
		return
	if not map.map_data.has(_tile_panel_hover_coords):
		return
	var cell: BoardCell = map.map_data[_tile_panel_hover_coords]
	if cell.active_tile_card == null:
		hide_tile_panel()
		return
	_update_occupied_inspect_overlay(cell)
	if map.tile_panel.visible:
		map.tile_panel.set_cell(cell, map.get_tile_screen_rect(_tile_panel_hover_coords))


## An upgrade changes a Kitchenware's rules text, so an open panel is filled again.
func _on_card_upgraded(tile: BoardCell, _card: TileCard) -> void:
	if tile != null and tile.coordinates == _tile_panel_hover_coords:
		refresh_current_hover()


func _show_locked_slot_tooltip(coords: Vector2i) -> void:
	if coords == _locked_tooltip_coords:
		return
	_locked_tooltip_coords = coords
	var text := LOCKED_MEAL_SLOT_TOOLTIP % StationManager.MEAL_SLOT_UNLOCK_LEVEL
	EventBus.toggle_tooltip.emit(true, text, map.get_tile_screen_rect(coords))


func _hide_locked_slot_tooltip() -> void:
	if _locked_tooltip_coords == Vector2i(-1, -1):
		return
	_locked_tooltip_coords = Vector2i(-1, -1)
	EventBus.toggle_tooltip.emit(false, "", Rect2())


func _set_panel_process(enabled: bool) -> void:
	set_process(enabled)


func _on_tile_panel_hover_timeout() -> void:
	_show_tile_panel_at_hover_coords()


func _show_tile_panel_at_hover_coords() -> void:
	if _tile_panel_hover_coords == Vector2i(-1, -1):
		return
	if not map.map_data.has(_tile_panel_hover_coords):
		return
	var cell: BoardCell = map.map_data[_tile_panel_hover_coords]
	if cell.active_tile_card == null:
		return
	map.tile_panel.set_cell(cell, map.get_tile_screen_rect(_tile_panel_hover_coords))
	_set_panel_process(true)


func _on_card_drag_started_hide_tile_panel(_card: CardUI) -> void:
	hide_tile_panel()


# Light tiles this placed card would affect. Skip the hovered cell, matching placement preview.
func _update_occupied_inspect_overlay(cell: BoardCell) -> void:
	_clear_occupied_inspect_overlay()
	if cell == null or cell.active_tile_card == null:
		return
	if map.card_placement_handler != null and map.card_placement_handler.is_card_selected:
		return

	var origin := cell.coordinates
	var tile_card := cell.active_tile_card
	var counted_coords := tile_card.get_trigger_preview_gold_coords(cell)
	for coords: Vector2i in tile_card.get_trigger_preview_coords(cell):
		if not map.is_in_map(coords):
			continue
		if coords == origin:
			continue
		if coords in counted_coords:
			map.stamp_dish_recipe_gold_highlight(coords)
			map._inspect_gold_highlight_coords.append(coords)
			continue
		map.card_highlight_overlay_layer.set_cell(
			coords,
			Board.CARD_HIGHLIGHT_SOURCE_ID,
			Board.OVERLAY_TILE_ATLAS_COORDS
		)
		map._inspect_highlight_coords.append(coords)


func _clear_occupied_inspect_overlay() -> void:
	for coords: Vector2i in map._inspect_highlight_coords:
		if map._card_highlight_still_needed(coords, false, true):
			continue
		map.card_highlight_overlay_layer.set_cell(coords, -1)
	map._inspect_highlight_coords.clear()
	map.clear_dish_recipe_gold_highlights_at(map._inspect_gold_highlight_coords)
	map._inspect_gold_highlight_coords.clear()


func _set_occupied_icon_hover(map_coords: Vector2i) -> void:
	if map_coords == _occupied_icon_hover_coords:
		return
	_play_inspect_hover_out_at(_occupied_icon_hover_coords)
	_occupied_icon_hover_coords = map_coords
	if map_coords == Vector2i(-1, -1):
		return
	if not map.map_data.has(map_coords):
		return
	var cell: BoardCell = map.map_data[map_coords]
	if cell.card_icon_ui == null:
		return
	cell.card_icon_ui.play_inspect_hover_in()


func _clear_occupied_icon_hover() -> void:
	_play_inspect_hover_out_at(_occupied_icon_hover_coords)
	_occupied_icon_hover_coords = Vector2i(-1, -1)


func _play_inspect_hover_out_at(coords: Vector2i) -> void:
	if coords == Vector2i(-1, -1):
		return
	if not map.map_data.has(coords):
		return
	var cell: BoardCell = map.map_data[coords]
	if cell.card_icon_ui == null:
		return
	cell.card_icon_ui.play_inspect_hover_out()
