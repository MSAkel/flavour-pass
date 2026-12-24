class_name Board
extends Node2D

# Live map state: tiles, cards, overlays, and save.
# Geometry lives on BoardLayout. Seated-card lookups live on BoardQuery.

var hover_ui: BoardHoverUI
var turn_resolver: BoardTurnResolver

@onready var tile_panel: TilePanel = get_node_or_null("../MainUI/TerrainTileUI")
@onready var base_layer: TileMapLayer = $BaseLayer
@onready var trigger_link_overlay: TriggerLinkOverlay = $TriggerLinkOverlay
@onready var selection_overlay_layer: TileMapLayer = $SelectionOverlayLayer
@onready var placement_valid_overlay_layer: TileMapLayer = $PlacementValidOverlayLayer
@onready var card_highlight_overlay_layer: TileMapLayer = $CardHighlightOverlayLayer
@onready var disabled_tile_overlay_layer: TileMapLayer = $DisabledTileOverlayLayer
@onready var fading_sector_overlay_layer: TileMapLayer = $FadingSectorOverlayLayer
# Counted dish-recipe seats. Own layer so gold modulate cannot leak onto other overlays.
var dish_recipe_gold_layer: TileMapLayer
# Seated cards the dragged copy would merge into. Own layer for the same reason.
var placement_merge_overlay_layer: TileMapLayer
# Meal slot fills, the level 3 padlock, and station type tints. Sits just above BaseLayer.
var station_overlay: StationBoardOverlay
# One badge per station at the right end of its row.
var _station_badges: Array[StationBadge] = []

# Selection and placement-valid overlays share one hover tile on source 0 in board.tscn.
const HOVER_OVERLAY_NORMAL := 0
const OVERLAY_TILE_ATLAS_COORDS := Vector2i(0, 0)
# Valid placement targets for restricted cards such as edge, first, or last segment tiles.
const PLACEMENT_VALID_OVERLAY_SOURCE_ID := HOVER_OVERLAY_NORMAL
const PLACEMENT_VALID_OVERLAY_MODULATE := Color(0.45, 0.88, 1.15, 0.72)
# TileCard trigger preview overlay on CardHighlightOverlayLayer.
const CARD_HIGHLIGHT_SOURCE_ID := 0
# Tile-shaped overlays sit under card icons.
# CardHighlightOverlayLayer tiles use per-tile z_index 3 in board.tscn so they paint above cell items_grid.
const TILE_OVERLAY_LAYER_Z_INDEX := 0
# Disabled and fading-sector layers each expose a single tile on source 0.
const OVERLAY_TILE_SOURCE_ID := 0

# Extra pixels added to tile_size so adjacent tile visuals do not touch. Negative overlaps neighbouring borders.
@export_range(-16, 64, 1) var cell_tile_gap_x: int = 4
@export_range(0, 64, 1) var cell_tile_gap_y: int = 8

# Square tile art size. tile_size = this + the X/Y gaps.
const CELL_TEXTURE_SIZE := Vector2i(104, 104)
# Placed card UI. Square token centered on the cell.
const CELL_CARD_SIZE := Vector2(112, 112)

# Atlas coords for the single base tile on BaseLayer (source 0)
const BASE_TILE_ATLAS_COORDS := Vector2i(0, 0)

var hovered_cell: Vector2i = Vector2i(-1, -1)
# Controller navigation focus, separate from mouse hover. See BoardGamepadFocus.
var _gamepad_focus := BoardGamepadFocus.new()
# Dictionary<Vector2i, BoardCell>
var map_data: Dictionary = {}
# Ring distances, trigger order, and segment grouping.
var _layout: BoardLayout
# Indexed seated-card lookups. Rebuilt with the board, occupancy updated on place/remove.
var query: BoardQuery
var _save_data: BoardSaveData
var _lookahead: BoardLookahead
# Nested visual refreshes must not restart a board-chip walk already in progress.
var _refreshing_board_chips: bool = false
# Scene Transform position, kept after generate_terrain recenters the board.
var _scene_position := Vector2.ZERO
var _scene_position_cached := false

# Card placement handler
var card_placement_handler: CardPlacementHandler
# Looked up on first use. Absent in headless playtests.
var _hand: Hand

var _event_highlighted_coords: Array[Vector2i] = []
# Valid placement target while a hand card is selected.
var _placement_preview_cell: Vector2i = Vector2i(-1, -1)
# Tiles lit when a card credits another segment's turn total.
var _flashed_segment_coords: Array[Vector2i] = []
var _flash_segment_generation: int = 0
## Occupied tiles lit while aiming a tile-target condiment.
var _condiment_target_coords: Array[Vector2i] = []
## Technique cell screen positions and the anchors built from them. See BoardTechniqueAnchors.
var _technique_anchors := BoardTechniqueAnchors.new()

## Gold wash on a dedicated layer so dish recipe seats do not recolor other card highlights.
const DISH_RECIPE_GOLD_MODULATE := Color(1.35, 1.05, 0.25, 1.0)
# How long a destination-segment flash stays visible during card activation.
const SEGMENT_CREDIT_FLASH_DURATION := 0.5
## Gap between a station's last spot and its badge, in map pixels.
const STATION_BADGE_GAP := 18.0
const STATION_BADGE_SCENE := preload("res://scenes/ui/station_badge/station_badge.tscn")

# Occupied-tile inspect overlay from get_trigger_preview_coords.
var _inspect_highlight_coords: Array[Vector2i] = []
# Inspect overlay seats currently stamped on dish_recipe_gold_layer.
var _inspect_gold_highlight_coords: Array[Vector2i] = []
# Placement and inspect seats currently stamped on dish_recipe_gold_layer.
var _dish_recipe_gold_coords: Array[Vector2i] = []
# True while the centre-screen event reveal is up. Board hover stays off so the
# inspect panel can't cover the event text or its Continue button.
var _event_reveal_open: bool = false
# Prep: the spot whose card is picked to move, and the spots lit for it (the pick and its targets).
var _prep_move_from := Vector2i(-1, -1)
var _prep_move_coords: Array[Vector2i] = []
# Prep: the spot pressed with the left button (a click, or a drag once the cursor moves far enough),
# where the press was (viewport pixels), and whether that card was already picked before the press.
var _prep_press_cell: BoardCell = null
var _prep_press_position := Vector2.ZERO
var _prep_press_was_picked := false
## Cursor travel (viewport pixels) that turns a press on a Prep card into a drag. Same as a hand card's.
const PREP_DRAG_START_PX := 8.0
## cooking_segment was set (an Hour started or finished resolving).
signal cooking_segment_changed

## Station (segment index) that cooks while an Hour resolves, -1 outside resolution. Only its cards
## fire, are retriggered or score. Set by BoardTurnResolver.resolve_turn.
## Cells on other Stations allowed to fire while cooking_segment cooks, each for one queued trigger
## (BoardTurnResolver.queue_guest_trigger: Complimentary Dish).
var guest_cells: Array[BoardCell] = []
var cooking_segment: int = -1:
	set(value):
		if cooking_segment == value:
			return
		cooking_segment = value
		cooking_segment_changed.emit()
## Playtest bot only: a what-if Hour cooks this Station instead of the Hour's own (-1 = off).
## PlaytestSim sets it so the bot can value a card on a Station that cooks later in the Day.
var playtest_cooking_override: int = -1


func _ready() -> void:
	_layout = BoardLayout.new()
	_layout.setup(self)
	query = BoardQuery.new()
	query.setup(self)
	_save_data = BoardSaveData.new()
	_save_data.setup(self, _layout)
	_lookahead = BoardLookahead.new()
	_lookahead.setup(self, _layout, _save_data)
	_gamepad_focus.setup(self, _layout)
	_technique_anchors.setup(self, _layout)
	# BoardCell fills stay under card icons.
	card_highlight_overlay_layer.z_index = TILE_OVERLAY_LAYER_Z_INDEX
	placement_valid_overlay_layer.z_index = TILE_OVERLAY_LAYER_Z_INDEX
	placement_valid_overlay_layer.modulate = PLACEMENT_VALID_OVERLAY_MODULATE
	_setup_dish_recipe_gold_layer()
	_setup_placement_merge_layer()
	_setup_station_overlay()
	_apply_square_tile_textures()
	_apply_tile_spacing()
	trigger_link_overlay.setup(self)
	generate_terrain()
	EventBus.turn_ended.connect(on_turn_ended)
	EventBus.condiment_fuses_changed.connect(_refresh_condiment_fuse_badges)
	# Dish chips read the technique recipe discount, so a roster change can move them.
	EventBus.technique_roster_changed.connect(refresh_board_output_chips)
	TechniqueManager.bind_board(self)
	StationManager.bind_board(self)
	EventBus.station_state_changed.connect(_on_station_state_changed)
	PerkManager.board_slots_changed.connect(sync_extra_slots)
	EventBus.second_chance_used.connect(_on_second_chance_used)
	EventBus.event_banner_shown.connect(_on_event_banner_shown)
	EventBus.event_banner_hidden.connect(_on_event_reveal_closed)
	EventBus.event_reveal_finished.connect(_on_event_reveal_closed)
	# A Prep move pick never outlives its stage, a play or a load.
	EventBus.prep_stage_changed.connect(clear_prep_move_pick)
	EventBus.prep_ended.connect(clear_prep_move_pick)
	EventBus.prep_ended.connect(_forget_prep_merges)
	EventBus.run_state_loaded.connect(clear_prep_move_pick)
	EventBus.card_played.connect(func(_card_ui: CardUI) -> void: clear_prep_move_pick())

	card_placement_handler = CardPlacementHandler.new()
	card_placement_handler.tile_map = self
	add_child(card_placement_handler)

	# Headless playtests have no TerrainTileUI. Hover setup would null-deref.
	if tile_panel != null:
		hover_ui = BoardHoverUI.new()
		hover_ui.name = "HoverUI"
		add_child(hover_ui)
		hover_ui.setup(self)
		# An overlay takes the mouse motion that would end a hover, so the tooltip would stay on top of it.
		UiManager.active_panel_changed.connect(_on_active_panel_changed)
		EventBus.station_choice_requested.connect(func(_type_id: String, _level: int) -> void: dismiss_hover_feedback())

	turn_resolver = BoardTurnResolver.new()
	turn_resolver.name = "TurnResolver"
	add_child(turn_resolver)
	turn_resolver.setup(self)


func _refresh_condiment_fuse_badges() -> void:
	for cell: BoardCell in get_all_cells_with_cards():
		if cell.card_icon_ui != null and cell.active_tile_card != null:
			cell.card_icon_ui.refresh_condiment_badges(cell.active_tile_card, cell.coordinates)
	_refresh_map_focus_overlays()
	if hover_ui != null:
		hover_ui.refresh_current_hover()


func _exit_tree() -> void:
	TechniqueManager.unbind_board(self)
	StationManager.unbind_board(self)
	_free_map_cells()


## Swap each overlay layer's authored cell PNG for a generated square tile in the same colours.
## BaseLayer keeps the box art set in board.tscn.
func _apply_square_tile_textures() -> void:
	var styles := {
		selection_overlay_layer: SquareTileTexture.HOVER,
		card_highlight_overlay_layer: SquareTileTexture.CARD_HIGHLIGHT,
		disabled_tile_overlay_layer: SquareTileTexture.DISABLED,
		fading_sector_overlay_layer: SquareTileTexture.FADING_SECTOR,
	}
	for layer: TileMapLayer in styles:
		if layer == null or layer.tile_set == null:
			continue
		var atlas := layer.tile_set.get_source(OVERLAY_TILE_SOURCE_ID) as TileSetAtlasSource
		if atlas != null:
			atlas.texture = SquareTileTexture.get_texture(styles[layer], CELL_TEXTURE_SIZE)


# Widen the grid cells past the tile texture, creating visible gaps.
# Atlas region follows the texture so a single tile still slices as one tile.
func _apply_tile_spacing() -> void:
	var spaced_tile_size := Vector2i(
		CELL_TEXTURE_SIZE.x + cell_tile_gap_x,
		CELL_TEXTURE_SIZE.y + cell_tile_gap_y
	)
	for layer: TileMapLayer in [
		base_layer,
		selection_overlay_layer,
		placement_valid_overlay_layer,
		card_highlight_overlay_layer,
		disabled_tile_overlay_layer,
		fading_sector_overlay_layer,
		dish_recipe_gold_layer,
	]:
		if layer == null or layer.tile_set == null:
			continue
		layer.tile_set.tile_size = spaced_tile_size
		_sync_tileset_atlas_regions(layer.tile_set)


## Slice each atlas as a single tile. Use the texture size when present so mismatched art still works.
func _sync_tileset_atlas_regions(tile_set: TileSet) -> void:
	for i in tile_set.get_source_count():
		var source := tile_set.get_source(tile_set.get_source_id(i))
		if source is TileSetAtlasSource:
			var atlas := source as TileSetAtlasSource
			if atlas.texture != null:
				atlas.texture_region_size = Vector2i(atlas.texture.get_size())
			else:
				atlas.texture_region_size = CELL_TEXTURE_SIZE


func _on_event_banner_shown(_event_name: String, dock_immediately: bool) -> void:
	if dock_immediately:
		return
	_event_reveal_open = true
	dismiss_hover_feedback()


func _on_event_reveal_closed() -> void:
	_event_reveal_open = false


## The Night: a left click on a placed card (not a Meal) locks or unlocks it at once
## (click_phase_cell). Read in _input because the card UI's button sits over the spot and takes the
## click first. Not while a perk pick covers the board (UiManager.is_board_input_blocked).
func _input(event: InputEvent) -> void:
	if UiManager.is_board_input_blocked():
		return
	if RoundFlow.is_in_prep():
		_prep_input(event)
		return
	if not RoundFlow.is_in_night():
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var coords := _mouse_map_coords()
	var cell := map_data.get(coords) as BoardCell
	if cell == null or cell.active_tile_card == null:
		return
	click_phase_cell(coords)
	get_viewport().set_input_as_handled()


## A click (or the pad's A) on a spot in Prep or at the Night: Prep picks, moves or swaps the
## unlocked board cards (_prep_move_click); the Night locks or unlocks the card (_night_lock_click).
## True when it did something.
func click_phase_cell(coords: Vector2i) -> bool:
	var cell := map_data.get(coords) as BoardCell
	if cell == null:
		return false
	var done := false
	if RoundFlow.is_in_prep():
		done = _prep_move_click(cell)
	elif RoundFlow.is_in_night() and cell.active_tile_card != null:
		done = _night_lock_click(cell)
	if done:
		AudioManager.play_sfx(UISounds.CLICK)
	return done


## Shown when a card is clicked at the Night with every lock used. Player-facing.
const NO_LOCKS_LEFT_MESSAGE := "No locks left tonight"


## The Night: locks or unlocks the card on cell (NightManager.toggle_lock). A Meal does nothing; a
## card with no lock left says so.
func _night_lock_click(cell: BoardCell) -> bool:
	if not NightManager.can_lock(cell):
		return false
	if NightManager.toggle_lock(self, cell.coordinates):
		return true
	if not PlaytestContext.skip_presentation:
		create_floating_text(floating_text_position_for_cell(cell.coordinates), NO_LOCKS_LEFT_MESSAGE, Color(1.0, 0.45, 0.45, 1.0))
	return false


## Prep: placed cards that aren't locked (a Meal, or a card placed this Prep) move by drag and drop or
## by clicks (the pad's A goes through click_phase_cell). A press on one picks it and lights the spots it
## can go to; dragging it lifts it onto the cursor (CardPlacementHandler.begin_board_drag) and the
## release drops it there, swapping with the card already there. Without a drag, a click on a lit spot
## moves the picked card; a click on its own spot or off the board drops the pick. A right click on one
## takes it back to the hand (return_prep_card_to_hand). Meals stay on Meal slots and other cards off
## them. A hand card held for placement wins. Nothing while the Meal offer is open.
func _prep_input(event: InputEvent) -> void:
	var handler := card_placement_handler
	if handler != null and handler.is_card_selected:
		_prep_press_cell = null
		return
	if handler != null and handler.is_board_dragging():
		_prep_drag_input(event)
		return
	if _prep_press_cell != null:
		if event is InputEventMouseMotion:
			if get_viewport().get_mouse_position().distance_to(_prep_press_position) >= PREP_DRAG_START_PX:
				_start_prep_drag()
				get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			# A click, not a drag: a second click on the picked card drops the pick.
			if _prep_press_was_picked:
				clear_prep_move_pick()
			_prep_press_cell = null
			get_viewport().set_input_as_handled()
			return
	if not (event is InputEventMouseButton and event.pressed):
		return
	if RoundFlow.is_choosing_meal():
		return
	var cell := map_data.get(_mouse_map_coords()) as BoardCell
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if return_prep_card_to_hand(cell):
			get_viewport().set_input_as_handled()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if cell == null:
		clear_prep_move_pick()
		return
	var from := map_data.get(_prep_move_from) as BoardCell
	# A picked card and a spot it can go to: the click moves it there.
	if from != null and from != cell and can_move_in_prep_to(from, cell):
		if _prep_move_click(cell):
			AudioManager.play_sfx(UISounds.CLICK)
			get_viewport().set_input_as_handled()
		return
	if can_move_in_prep(cell):
		_prep_press_was_picked = from == cell
		_prep_press_cell = cell
		_prep_press_position = get_viewport().get_mouse_position()
		_set_prep_move_pick(cell.coordinates)
		AudioManager.play_sfx(UISounds.CLICK)
		get_viewport().set_input_as_handled()
		return
	if _prep_move_click(cell):
		AudioManager.play_sfx(UISounds.CLICK)
		get_viewport().set_input_as_handled()


## While a Prep card is dragged: the left release drops it, a right click (or cancel) puts it back.
## Motion is taken here so the board's hover panel stays shut under the dragged card.
func _prep_drag_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		card_placement_handler.end_board_drag()
		clear_prep_move_pick()
		get_viewport().set_input_as_handled()
	elif (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed) \
			or event.is_action_pressed("ui_cancel"):
		clear_prep_move_pick()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		get_viewport().set_input_as_handled()


func _start_prep_drag() -> void:
	var cell := _prep_press_cell
	_prep_press_cell = null
	if not can_move_in_prep(cell) or card_placement_handler == null:
		return
	dismiss_hover_feedback()
	_set_prep_move_pick(cell.coordinates)
	card_placement_handler.begin_board_drag(cell)


## True when a right click in Prep takes something on cell back to the hand: a card merged onto this
## Prep (locked or not), or a card that isn't locked (see return_prep_card_to_hand).
func can_return_prep_card(cell: BoardCell) -> bool:
	if not RoundFlow.is_in_prep() or RoundFlow.is_choosing_meal() or cell == null or cell.active_tile_card == null:
		return false
	return cell.active_tile_card.merged_in_prep or can_move_in_prep(cell)


## Prep, a right click: takes back what was played on cell this Prep. A card upgraded by a merge this
## Prep is unmerged: it stays on the board, regular again, and the copy merged onto it goes back to the
## hand. Otherwise a card that isn't locked (a Meal, or a card placed this Prep) leaves the board for
## the hand. A deck card gets its Prep play back (DeckManager.take_back_to_hand); a Meal rejoins the
## hand, still owned. Locked cards never leave. Not while the Meal offer is open. False when it can't.
func return_prep_card_to_hand(cell: BoardCell) -> bool:
	if not can_return_prep_card(cell):
		return false
	var card := cell.active_tile_card
	clear_prep_move_pick()
	deal_back_from(cell, card.id)
	if card.merged_in_prep:
		card.merged_in_prep = false
		card.upgraded = false
		refresh_board_output_chips()
		cell.refresh_tile_card_visual_state()
		if hover_ui != null:
			hover_ui.refresh_current_hover()
		NightManager.refresh_badges(self)
		RunLedger.forget_card_played(card.id)
		DeckManager.take_back_to_hand(card)
		AudioManager.play_sfx(UISounds.CLICK)
		return true
	if card is MealCard:
		if not MealManager.unplace(self, cell):
			return false
		var meal_ids: Array[String] = [card.id]
		DeckManager.deal_meals(meal_ids)
	else:
		cell.remove_tile_card()
		RunLedger.forget_card_played(card.id)
		DeckManager.take_back_to_hand(card)
		refresh_board_output_chips()
		StationManager.evaluate_station_types()
	AudioManager.play_sfx(UISounds.CLICK)
	return true


## The next hand card with card_id flies in from cell's card instead of the deck pile. Call it before
## the card leaves cell.
func deal_back_from(cell: BoardCell, card_id: String) -> void:
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	if hand == null or cell.card_icon_ui == null or PlaytestContext.skip_presentation:
		return
	var icon := cell.card_icon_ui
	hand.deal_next_from_rect(card_id, icon.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, icon.size))


## Service started: Prep's merges can't be undone any more.
func _forget_prep_merges() -> void:
	for cell: BoardCell in get_all_cells_with_cards():
		cell.active_tile_card.merged_in_prep = false


func _prep_move_click(cell: BoardCell) -> bool:
	if RoundFlow.is_choosing_meal():
		return false
	var from := map_data.get(_prep_move_from) as BoardCell
	if from == null or from.active_tile_card == null:
		if not can_move_in_prep(cell):
			clear_prep_move_pick()
			return false
		_set_prep_move_pick(cell.coordinates)
		return true
	if cell == from:
		clear_prep_move_pick()
		return true
	if move_in_prep(from, cell):
		clear_prep_move_pick()
		return true
	# Not a spot the picked card can go to: another movable card is picked instead.
	if can_move_in_prep(cell):
		_set_prep_move_pick(cell.coordinates)
		return true
	return false


## True when the card on cell may be moved in Prep: any placed card that isn't locked.
func can_move_in_prep(cell: BoardCell) -> bool:
	return cell != null and cell.active_tile_card != null and not NightManager.is_locked(cell.coordinates)


## True when the card on from may move to to in Prep (see move_in_prep).
func can_move_in_prep_to(from: BoardCell, to: BoardCell) -> bool:
	if not can_move_in_prep(from) or to == null or to == from or to.is_placement_blocked():
		return false
	if NightManager.is_locked(to.coordinates):
		return false
	var card := from.active_tile_card
	if card is MealCard:
		return MealManager.can_place(self, card.id, to)
	if not card.can_place_on_tile(to):
		return false
	var occupant := to.active_tile_card
	return occupant == null or occupant.can_place_on_tile(from)


## Prep: moves the card on from to to, swapping with the card there. Uses no play, and the cards keep
## everything they carry (upgraded, Garnish, growth). Locked cards never move. False when it can't.
func move_in_prep(from: BoardCell, to: BoardCell) -> bool:
	if not can_move_in_prep_to(from, to):
		return false
	var card := from.active_tile_card
	if card is MealCard:
		return MealManager.place(self, card.id, to)
	var occupant := to.active_tile_card
	from.remove_tile_card()
	if occupant != null:
		to.remove_tile_card()
		from.restore_placed_tile_card(occupant)
	to.restore_placed_tile_card(card)
	if not PlaytestContext.skip_presentation:
		for cell: BoardCell in [from, to]:
			if cell.card_icon_ui != null:
				cell.card_icon_ui.play_placement_animation()
	refresh_board_output_chips()
	StationManager.evaluate_station_types()
	return true


## The spot whose card is picked to move in Prep, or (-1, -1).
func get_prep_move_pick() -> Vector2i:
	return _prep_move_from


func _set_prep_move_pick(coords: Vector2i) -> void:
	_clear_prep_move_highlights()
	_prep_move_from = coords
	var from := map_data.get(coords) as BoardCell
	if from == null:
		return
	_prep_move_coords.append(coords)
	for cell: BoardCell in map_data.values():
		if can_move_in_prep_to(from, cell):
			_prep_move_coords.append(cell.coordinates)
	for lit: Vector2i in _prep_move_coords:
		card_highlight_overlay_layer.set_cell(lit, CARD_HIGHLIGHT_SOURCE_ID, OVERLAY_TILE_ATLAS_COORDS)


## Drops the Prep move pick and its highlights, and puts back a card being dragged.
func clear_prep_move_pick() -> void:
	_prep_press_cell = null
	if card_placement_handler != null and card_placement_handler.is_board_dragging():
		card_placement_handler.cancel_board_drag()
	_prep_move_from = Vector2i(-1, -1)
	_clear_prep_move_highlights()


func _clear_prep_move_highlights() -> void:
	var previous := _prep_move_coords.duplicate()
	_prep_move_coords.clear()
	for coords: Vector2i in previous:
		if _card_highlight_still_needed(coords, false):
			continue
		card_highlight_overlay_layer.set_cell(coords, -1)


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_processing_turn or _event_reveal_open:
		dismiss_hover_feedback()
		return

	if event is InputEventMouseMotion:
		if card_placement_handler.is_card_selected:
			# CardPlacementHandler drives tile-panel inspect during placement drag.
			pass
		elif _is_cursor_on_hand_card():
			# A lifted hand card covers the bottom cells. Do not inspect tiles through it.
			dismiss_hover_feedback()
		else:
			_update_hover_highlight()
			if hover_ui != null:
				hover_ui.update_tile_panel_hover(_mouse_map_coords())


func _is_cursor_on_hand_card() -> bool:
	if not is_instance_valid(_hand):
		_hand = get_tree().get_first_node_in_group("run_hand") as Hand
	return _hand != null and _hand.is_mouse_on_card()


func _update_hover_highlight() -> void:
	var map_coords: Vector2i = _mouse_map_coords()
	var previous_hovered := hovered_cell

	if is_in_map(map_coords) and is_tile_interactable(map_coords):
		if map_coords == hovered_cell:
			return
		hovered_cell = map_coords
	else:
		hovered_cell = Vector2i(-1, -1)

	if hovered_cell != previous_hovered:
		_refresh_map_focus_overlays()


func _mouse_map_coords() -> Vector2i:
	return base_layer.local_to_map(to_local(get_global_mouse_position()))


func _clear_selection_hover_highlight() -> void:
	if hovered_cell == Vector2i(-1, -1):
		return
	hovered_cell = Vector2i(-1, -1)
	_refresh_map_focus_overlays()


func _on_active_panel_changed(panel: Control) -> void:
	if panel != null:
		dismiss_hover_feedback()


## Dismisses any map hover feedback when gameplay is covered by another UI.
func dismiss_hover_feedback() -> void:
	if hover_ui != null:
		hover_ui.hide_tile_panel()
	_clear_selection_hover_highlight()


## Refreshes tile cards and hover selection.
func _refresh_map_focus_overlays() -> void:
	_refresh_tile_card_visibility()
	_refresh_segment_role_highlights()


func _refresh_tile_card_visibility() -> void:
	for cell: BoardCell in get_all_cells_with_cards():
		cell._apply_display_mode()


func set_placement_preview_cell(coords: Vector2i) -> void:
	if _placement_preview_cell == coords:
		return
	_placement_preview_cell = coords
	_refresh_map_focus_overlays()


func clear_placement_preview() -> void:
	set_placement_preview_cell(Vector2i(-1, -1))


## Cyan wash for legal placement tiles while a restricted card is selected.
func stamp_placement_valid_highlight(coords: Vector2i) -> void:
	placement_valid_overlay_layer.set_cell(
		coords,
		PLACEMENT_VALID_OVERLAY_SOURCE_ID,
		OVERLAY_TILE_ATLAS_COORDS
	)


func clear_placement_valid_highlights() -> void:
	placement_valid_overlay_layer.clear()


func _setup_placement_merge_layer() -> void:
	placement_merge_overlay_layer = TileMapLayer.new()
	placement_merge_overlay_layer.name = "PlacementMergeOverlayLayer"
	placement_merge_overlay_layer.tile_set = card_highlight_overlay_layer.tile_set
	placement_merge_overlay_layer.z_index = TILE_OVERLAY_LAYER_Z_INDEX
	placement_merge_overlay_layer.modulate = DISH_RECIPE_GOLD_MODULATE
	add_child(placement_merge_overlay_layer)


## Gold wash on seated cards the selected hand card would merge into.
func stamp_placement_merge_highlight(coords: Vector2i) -> void:
	placement_merge_overlay_layer.set_cell(
		coords,
		CARD_HIGHLIGHT_SOURCE_ID,
		OVERLAY_TILE_ATLAS_COORDS
	)


func clear_placement_merge_highlights() -> void:
	placement_merge_overlay_layer.clear()


func _setup_station_overlay() -> void:
	station_overlay = StationBoardOverlay.new()
	station_overlay.name = "StationOverlay"
	station_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	station_overlay.z_index = TILE_OVERLAY_LAYER_Z_INDEX
	add_child(station_overlay)
	# Draw over the dashed base cells and under every overlay layer and seated card.
	move_child(station_overlay, base_layer.get_index() + 1)
	station_overlay.setup(self)


## Redraws Meal slot locks, station tints and badges after a station change.
func refresh_station_visuals() -> void:
	if station_overlay != null:
		station_overlay.refresh()
	_ensure_station_badges()


func _on_station_state_changed(segment_index: int) -> void:
	refresh_station_visuals()
	# A Meal slot can lock or unlock under a seated Meal. Re-dim it.
	for cell: BoardCell in get_cells_in_segment(segment_index):
		cell.refresh_own_visuals()
	refresh_board_output_chips()


## Badges sit in one column right of the board, centered on each station row.
func _ensure_station_badges() -> void:
	if not StationManager.SHOW_STATION_UI:
		return
	var segment_count := get_segment_count()
	if segment_count <= 0:
		return
	while _station_badges.size() < segment_count:
		var badge := STATION_BADGE_SCENE.instantiate() as StationBadge
		badge.name = "StationBadge%d" % _station_badges.size()
		add_child(badge)
		badge.setup(self, _station_badges.size())
		_station_badges.append(badge)
	var right_edge := -INF
	for segment_index in segment_count:
		var first := _layout.get_first_tile_coords_in_segment(segment_index)
		var last := _layout.get_last_tile_coords_in_segment(segment_index)
		right_edge = maxf(right_edge, maxf(base_layer.map_to_local(first).x, base_layer.map_to_local(last).x))
	for segment_index in segment_count:
		var badge := _station_badges[segment_index]
		var first := _layout.get_first_tile_coords_in_segment(segment_index)
		var center_y := base_layer.position.y + base_layer.map_to_local(first).y
		badge.reset_size()
		var badge_size := badge.get_combined_minimum_size()
		var x := base_layer.position.x + right_edge + CELL_TEXTURE_SIZE.x * 0.5 + STATION_BADGE_GAP
		badge.position = Vector2(x, center_y - badge_size.y * 0.5)


func _setup_dish_recipe_gold_layer() -> void:
	dish_recipe_gold_layer = TileMapLayer.new()
	dish_recipe_gold_layer.name = "DishRecipeGoldOverlayLayer"
	dish_recipe_gold_layer.tile_set = card_highlight_overlay_layer.tile_set
	dish_recipe_gold_layer.z_index = TILE_OVERLAY_LAYER_Z_INDEX
	dish_recipe_gold_layer.modulate = DISH_RECIPE_GOLD_MODULATE
	add_child(dish_recipe_gold_layer)


## Gold wash on a prefix seat whose card will count toward the dish's plated output.
func stamp_dish_recipe_gold_highlight(coords: Vector2i) -> void:
	if coords in _dish_recipe_gold_coords:
		return
	_dish_recipe_gold_coords.append(coords)
	dish_recipe_gold_layer.set_cell(
		coords,
		CARD_HIGHLIGHT_SOURCE_ID,
		OVERLAY_TILE_ATLAS_COORDS
	)


func clear_dish_recipe_gold_highlights_at(coords_list: Array[Vector2i]) -> void:
	for coords: Vector2i in coords_list:
		_dish_recipe_gold_coords.erase(coords)
		dish_recipe_gold_layer.set_cell(coords, -1)


func _refresh_card_highlight_modulate() -> void:
	if not _condiment_target_coords.is_empty():
		card_highlight_overlay_layer.modulate = Color(0.55, 1.15, 0.85, 1.0)
		return
	card_highlight_overlay_layer.modulate = Color.WHITE


func _get_map_focus_cell() -> Vector2i:
	if _placement_preview_cell != Vector2i(-1, -1):
		return _placement_preview_cell
	if InputManager.is_using_gamepad() and _gamepad_focus.focus_cell != Vector2i(-1, -1):
		return _gamepad_focus.focus_cell
	return hovered_cell


#region Gamepad focus
# The work lives in BoardGamepadFocus. These stay as the public entry points.

func get_gamepad_focus_cell() -> Vector2i:
	return _gamepad_focus.focus_cell


func get_default_gamepad_focus_cell() -> Vector2i:
	return _gamepad_focus.get_default_focus_cell()


func ensure_gamepad_focus() -> void:
	_gamepad_focus.ensure_focus()


func set_gamepad_focus_cell(coords: Vector2i) -> void:
	_gamepad_focus.set_focus_cell(coords)


func clear_gamepad_focus() -> void:
	_gamepad_focus.clear_focus()


## Moves controller focus. Horizontal input wraps across row ends onto the next row.
## Vertical input keeps the same board column lane across rows.
func move_gamepad_focus(direction: Vector2) -> void:
	_gamepad_focus.move_focus(direction)


func inspect_gamepad_focus_tile() -> void:
	_gamepad_focus.inspect_focus_tile()

#endregion


func _refresh_segment_role_highlights() -> void:
	selection_overlay_layer.clear()

	var focus_cell := _get_map_focus_cell()
	if focus_cell != Vector2i(-1, -1):
		_stamp_hover_selection(focus_cell)


func _stamp_hover_selection(coords: Vector2i) -> void:
	selection_overlay_layer.set_cell(
		coords,
		HOVER_OVERLAY_NORMAL,
		OVERLAY_TILE_ATLAS_COORDS
	)


## Recompute output chips that read other placed cards. Dishes, steak-style ingredients, and similar.
func refresh_board_output_chips() -> void:
	if _refreshing_board_chips:
		return
	_refreshing_board_chips = true
	for cell: BoardCell in get_all_cells_with_cards():
		if cell.active_tile_card == null or cell.card_icon_ui == null:
			continue
		cell.card_icon_ui.refresh_output_chip(cell.active_tile_card)
	_refreshing_board_chips = false


## Kept for older call sites. Refreshes every context-sensitive board chip, not just dishes.
func refresh_dish_output_chips() -> void:
	refresh_board_output_chips()


## Screen rect of a station's badge. Empty when badges are hidden (StationManager.SHOW_STATION_UI).
func get_station_badge_screen_rect(segment_index: int) -> Rect2:
	if segment_index < 0 or segment_index >= _station_badges.size():
		return Rect2()
	var badge := _station_badges[segment_index]
	return badge.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, badge.size)


## Screen rect of a station's badge plus the Night's "+1 Level" button under it while it shows. Empty when badges are hidden.
func get_station_badge_with_actions_screen_rect(segment_index: int) -> Rect2:
	var rect := get_station_badge_screen_rect(segment_index)
	if rect.size == Vector2.ZERO:
		return rect
	var actions := _station_badges[segment_index].get_node_or_null("%PhaseRow") as Control
	if actions != null and actions.is_visible_in_tree():
		rect = rect.merge(actions.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, actions.size))
	return rect


# Convert a map cell into a viewport/CanvasLayer rect so the panel aligns with the camera.
func get_tile_screen_rect(coords: Vector2i) -> Rect2:
	var tile_size := Vector2(CELL_TEXTURE_SIZE)
	var center_local: Vector2 = base_layer.map_to_local(coords)
	var top_left_local: Vector2 = center_local - tile_size * 0.5
	# Use the canvas transform so Camera2D position/zoom are included.
	var canvas_xform: Transform2D = base_layer.get_global_transform_with_canvas()
	var screen_pos: Vector2 = canvas_xform * top_left_local
	var screen_size: Vector2 = canvas_xform.basis_xform(tile_size).abs()
	return Rect2(screen_pos, screen_size)


## True when coords belong to a tile on this map.
func is_in_map(coords: Vector2i) -> bool:
	return map_data.has(coords)


## Locked Meal slots exist on the map but cannot be played on.
func is_tile_interactable(coords: Vector2i) -> bool:
	if not is_in_map(coords):
		return false
	return not map_data[coords].is_placement_blocked()


## Outer ring tiles have at least one cell neighbor direction that leaves the map.
func is_edge_tile(coords: Vector2i) -> bool:
	if query == null:
		return false
	return query.is_edge_tile(coords)


## Every seated card currently on the map.
## card_type: TileCardType, or TileCard.PRODUCER_TYPE_FILTER for seated Ingredients.
func get_all_placed_tile_cards(card_type: Variant = null) -> Array[TileCard]:
	if query == null:
		return []
	return query.placed_cards(card_type)


## True when a placed card can fire during its own trigger-order slot this turn.
## A Meal left in a station's second slot after the station drops below level 3 sits idle.
## While an Hour resolves, only the cooking Station's cards fire (see cooking_segment).
func is_tile_card_active(cell: BoardCell) -> bool:
	if cell == null or cell.active_tile_card == null:
		return false
	if cooking_segment >= 0 and get_segment_index(cell.coordinates) != cooking_segment and not cell in guest_cells:
		return false
	return is_tile_card_present(cell)


## True when a placed card counts as there for cards that read their neighbours (kind rules, the
## Seasoning bonus), whichever Station cooks: not disabled, blocked or on a locked Meal slot.
func is_tile_card_present(cell: BoardCell) -> bool:
	if cell == null or cell.active_tile_card == null:
		return false
	if StationManager.is_meal_slot_locked(cell.coordinates):
		return false
	# 86'd.
	if EventManager.is_card_blocked(cell):
		return false
	return cell.active_tile_card.is_active


## The Station that cooks in the given Hour of the Day (1-based): one Station per Hour, top to bottom,
## so each cooks once a Day. Hours past the last Station wrap to the top (untuned; a Day has 4 Hours
## and the board 4 Stations, so this only matters if either changes). Reverse Service cooks bottom up.
func get_cooking_segment_for_hour(hour_number: int) -> int:
	var count := get_segment_count()
	if count <= 0:
		return -1
	var index := posmod(hour_number - 1, count)
	if EventManager.is_cooking_reversed():
		return count - 1 - index
	return index


## The Station that cooks this Hour.
func get_cooking_segment() -> int:
	if playtest_cooking_override >= 0:
		return playtest_cooking_override
	return get_cooking_segment_for_hour(GameManager.get_turn_number())


## Inactive cards are skipped instantly during trigger order.
func _is_bypassed_in_trigger_order(cell: BoardCell) -> bool:
	if cell.active_tile_card == null:
		return false
	return not is_tile_card_active(cell)


## True when another card may queue or target this card this turn.
func is_tile_card_triggerable(cell: BoardCell) -> bool:
	return is_tile_card_active(cell)


## BoardCell tiles that currently hold a card.
func get_all_cells_with_cards() -> Array[BoardCell]:
	if query == null:
		return []
	return query.occupied_cells()


func _place_cell_tile(offset: Vector2i) -> void:
	var h := BoardCell.new(offset)
	h.setup(self)
	map_data[offset] = h
	base_layer.set_cell(offset, 0, BASE_TILE_ATLAS_COORDS)


## Builds the shared kitchen board: four stations of eight cells.
func generate_terrain() -> void:
	_free_map_cells()
	base_layer.clear()
	selection_overlay_layer.clear()
	placement_valid_overlay_layer.clear()
	hovered_cell = Vector2i(-1, -1)
	_placement_preview_cell = Vector2i(-1, -1)
	_gamepad_focus.focus_cell = Vector2i(-1, -1)
	card_highlight_overlay_layer.clear()
	_prep_move_from = Vector2i(-1, -1)
	_prep_move_coords.clear()
	if dish_recipe_gold_layer != null:
		dish_recipe_gold_layer.clear()
	_dish_recipe_gold_coords.clear()
	_inspect_gold_highlight_coords.clear()
	disabled_tile_overlay_layer.clear()
	fading_sector_overlay_layer.clear()
	card_highlight_overlay_layer.modulate = Color.WHITE

	var cells := BoardLayout.compute_board_cells(base_layer)
	for coords: Vector2i in cells:
		_place_cell_tile(coords)

	var cell_center := BoardLayout.board_cell_center(cells)
	_layout.reset(cell_center)
	if query != null:
		query.rebuild_spatial_index()
	if map_data.size() != BoardLayout.BOARD_TILE_COUNT:
		push_warning("Board: expected %d kitchen tiles, got %d." % [BoardLayout.BOARD_TILE_COUNT, map_data.size()])
	_layout.reset_turn_results()
	_center_map_on_origin()
	# After centering, so an extra spot sticks out to the left instead of shifting the board.
	sync_extra_slots()
	refresh_station_visuals()


## Extra regular spots from event perks (Front Counter, Back Counter: PerkManager.extra_slot_rows): one
## more cell at the left end of each listed row, so the row's existing spots and its Meal slots (the
## last two) keep their coords. An extra spot no longer owned goes away when empty (a new run, tests).
func sync_extra_slots() -> void:
	var wanted := PerkManager.extra_slot_rows()
	var changed := false
	for row in BoardLayout.BOARD_ROW_LENGTHS.size():
		var coords := _extra_slot_coords(row)
		var has_cell := map_data.has(coords)
		if row in wanted and not has_cell:
			_place_cell_tile(coords)
			changed = true
		elif not (row in wanted) and has_cell:
			var cell := map_data[coords] as BoardCell
			if cell.active_tile_card != null:
				continue
			cell.dispose()
			map_data.erase(coords)
			base_layer.erase_cell(coords)
			changed = true
	if not changed:
		return
	_layout.invalidate_caches()
	_layout.reset(_layout.get_cell_center())
	if query != null:
		query.rebuild_spatial_index()
	_layout.reset_turn_results()
	refresh_station_visuals()
	refresh_board_output_chips()


## The extra spot's coords for a board row: left of the row's first regular spot.
func _extra_slot_coords(row: int) -> Vector2i:
	var row_start := BoardLayout.BOARD_ORIGIN
	for _i in row:
		row_start = base_layer.get_neighbor_cell(row_start, TileSet.CELL_NEIGHBOR_BOTTOM_SIDE)
	return base_layer.get_neighbor_cell(row_start, TileSet.CELL_NEIGHBOR_LEFT_SIDE)


## Overtime (event perk): says so over the Station that cooks the extra Turn.
func _on_second_chance_used() -> void:
	if PlaytestContext.skip_presentation:
		return
	var coords := get_first_tile_coords_in_segment(get_cooking_segment())
	if coords.x < 0:
		return
	create_floating_text(floating_text_position_for_cell(coords), "Overtime! One more %s" % GameTerms.HOUR, Color(1.0, 0.84, 0.25, 1.0))


## Frees BoardCell UI Controls and drops dict refs so Nodes/RefCounted tiles cannot pile up.
func _free_map_cells() -> void:
	for cell: BoardCell in map_data.values():
		if cell != null:
			cell.dispose()
	map_data.clear()
	# map_data.clear() does not touch layout or query caches. Stale coords would crash turn resolution.
	if query != null:
		query.clear()
	if _layout != null:
		_layout.invalidate_caches()


## Occupancy changed on a live cell. Keeps BoardQuery's card-to-cell index current and
## re-checks station types once the edit settles (a card leaving can cost a station its type).
func notify_tile_card_occupancy_changed(cell: BoardCell, previous: TileCard, current: TileCard) -> void:
	if query != null:
		query.set_occupancy(cell, previous, current)
	StationManager.queue_type_evaluation()


## Tile 180 degrees from coords around the map center.
func get_opposite_coords(coords: Vector2i) -> Vector2i:
	return _layout.get_opposite_coords(coords)


## All map coordinates sorted by the active trigger-order rule.
func get_coords_in_trigger_order() -> Array[Vector2i]:
	return _layout.get_coords_in_trigger_order()


## All board cells in trigger order.
func get_cells_in_trigger_order() -> Array[BoardCell]:
	if query == null:
		return []
	return query.cells_in_trigger_order()


## Station (row) index for a tile, or -1 when the tile is not on the board.
func get_segment_index(coords: Vector2i) -> int:
	return _layout.get_segment_index(coords)


## Shows the station badge tooltip for the station holding coords. False when coords is off the board.
func show_station_info_at(coords: Vector2i) -> bool:
	var segment := get_segment_index(coords)
	if segment < 0 or segment >= _station_badges.size():
		return false
	_station_badges[segment].show_tooltip()
	return true


## Prep: opens (or closes) the StationPicker for the station holding coords, as a click on its badge
## does. False when coords is off the board.
func request_station_picker_at(coords: Vector2i) -> bool:
	var segment := get_segment_index(coords)
	if segment < 0 or segment >= _station_badges.size():
		return false
	_station_badges[segment].request_picker()
	return true


## True when coords is the first tile in its segment (trigger-order start).
func is_first_tile_in_segment(coords: Vector2i) -> bool:
	return _layout.is_first_tile_in_segment(coords)


## True when coords is the last tile in its segment (trigger-order end).
func is_last_tile_in_segment(coords: Vector2i) -> bool:
	return _layout.is_last_tile_in_segment(coords)


## First tile coordinates in a segment, or Vector2i(-1, -1) when the index is invalid.
func get_first_tile_coords_in_segment(segment_index: int) -> Vector2i:
	return _layout.get_first_tile_coords_in_segment(segment_index)


## Last tile coordinates in a segment, or Vector2i(-1, -1) when the index is invalid.
func get_last_tile_coords_in_segment(segment_index: int) -> Vector2i:
	return _layout.get_last_tile_coords_in_segment(segment_index)


## Cards on a station's regular (non-Meal) spots. Station types and Meal requirements read these.
func get_regular_tile_cards(segment_index: int) -> Array[TileCard]:
	var cards: Array[TileCard] = []
	for cell: BoardCell in get_cells_in_segment(segment_index):
		if cell.active_tile_card != null and not is_meal_slot(cell.coordinates):
			cards.append(cell.active_tile_card)
	return cards


## True for the Meal-only seats at the end of each station.
func is_meal_slot(coords: Vector2i) -> bool:
	return _layout.is_meal_slot(coords)


## 0 or 1 for Meal slots, -1 for regular seats.
func get_meal_slot_index(coords: Vector2i) -> int:
	return _layout.get_meal_slot_index(coords)


func get_meal_slot_coords(segment_index: int) -> Array[Vector2i]:
	return _layout.get_meal_slot_coords(segment_index)


## Tile count for a segment index, or 0 when the index is invalid.
func get_segment_size(segment_index: int) -> int:
	return _layout.get_segment_size(segment_index)


func build_segments() -> Array[Array]:
	return _layout.build_segments()


func mark_segment_resolved(segment_index: int) -> bool:
	if not _layout.mark_segment_resolved(segment_index):
		return false
	return true


func is_segment_resolved(segment_index: int) -> bool:
	return _layout.is_segment_resolved(segment_index)




func get_segment_destroys(segment_index: int) -> int:
	return _layout.get_segment_destroys(segment_index)


## Records a Destroy on the card's segment for the Hour results.
func notify_card_destroyed(tile_card: TileCard) -> void:
	var cell := get_cell_for_tile_card(tile_card)
	if cell == null:
		return
	_layout.add_segment_destroy(get_segment_index(cell.coordinates))
	TechniqueManager.before_card_destroyed(cell, tile_card)


## Number of chef-specific segments on the current map.
func get_segment_count() -> int:
	return _layout.build_segments().size()


## All board cells in one segment.
func get_cells_in_segment(segment_index: int) -> Array[BoardCell]:
	if query == null:
		return []
	return query.cells_in_segment(segment_index)


## Clears per-segment turn totals at the start of turn resolution.
func reset_hour_results() -> void:
	_layout.reset_turn_results()
	EventBus.hour_results_reset.emit()


## Records Flavour produced by a card on its spot's segment.
func add_turn_flavour_for_tile(tile: BoardCell, amount: int) -> void:
	add_turn_flavour_for_segment(get_segment_index(tile.coordinates), amount)


## Records Flavour on a segment by index. Used when a card credits another segment.
func add_turn_flavour_for_segment(segment_index: int, amount: int) -> void:
	if amount == 0:
		return

	_layout.add_segment_turn_flavour(segment_index, amount)
	HourLedger.record("f", segment_index, amount)
	_emit_hour_results_changed(segment_index)


## Records additive mult produced by a card on its tile's segment.
func add_turn_additive_mult_for_tile(tile: BoardCell, amount: float) -> void:
	add_turn_additive_mult_for_segment(get_segment_index(tile.coordinates), amount)


## Records additive mult on a segment by index. Used when a card credits another segment.
func add_turn_additive_mult_for_segment(segment_index: int, amount: float) -> void:
	if is_zero_approx(amount):
		return

	_layout.add_segment_additive_mult(segment_index, amount)
	HourLedger.record("a", segment_index, amount)
	_emit_hour_results_changed(segment_index)


## Records multiplicative mult produced by a card on its tile's segment.
func multiply_turn_multiplicative_mult_for_tile(tile: BoardCell, factor: float) -> void:
	multiply_turn_multiplicative_mult_for_segment(get_segment_index(tile.coordinates), factor)


## Records multiplicative mult on a segment by index. Used when a card credits another segment.
func multiply_turn_multiplicative_mult_for_segment(segment_index: int, factor: float) -> void:
	if is_zero_approx(factor):
		return

	_layout.multiply_segment_multiplicative_mult(segment_index, factor)
	HourLedger.record("x", segment_index, factor)
	_emit_hour_results_changed(segment_index)


## Records gold produced by a card on its tile's segment and updates the gold pool.
func add_turn_gold_for_tile(tile: BoardCell, amount: int) -> void:
	if amount == 0:
		return
	var segment_index := get_segment_index(tile.coordinates)
	_layout.add_segment_turn_gold(segment_index, amount)
	HourLedger.record("g", segment_index, amount)
	EconomyManager.add(amount)
	_emit_hour_results_changed(segment_index)


## Notifies UI of the latest hour Flavour, Mult, and Gold.
func _emit_hour_results_changed(segment_index: int) -> void:
	EventBus.hour_results_changed.emit(
		segment_index,
		_layout.get_hour_flavour(),
		_layout.get_hour_additive_mult(),
		_layout.get_hour_gold()
	)


## Hour Rating is Flavour x Additive. xMult already folded into Additive as cards fire.
func _apply_segment_turn_totals_to_game_manager() -> void:
	var flavour := get_hour_flavour()
	var additive_mult := get_hour_additive_mult()
	var contribution := GameManager.compute_hour_turn_contribution(flavour, additive_mult)
	var contributions: Array[int] = [contribution]
	RunLedger.record_turn_segment_peaks(contributions)
	GameManager.turn_score = contribution


func get_segment_turn_flavour(segment_index: int) -> int:
	return _layout.get_segment_turn_flavour(segment_index)


func get_segment_additive_mult(segment_index: int) -> float:
	return _layout.get_segment_additive_mult(segment_index)


func get_segment_multiplicative_mult(segment_index: int) -> float:
	return _layout.get_segment_multiplicative_mult(segment_index)

func get_segment_turn_gold(segment_index: int) -> int:
	return _layout.get_segment_turn_gold(segment_index)


func get_hour_flavour() -> int:
	if _layout == null:
		return 0
	return _layout.get_hour_flavour()


func get_hour_additive_mult() -> float:
	if _layout == null:
		return 1.0
	return _layout.get_hour_additive_mult()


func get_hour_gold() -> int:
	if _layout == null:
		return 0
	return _layout.get_hour_gold()


## Activations on a segment this turn, including the activation currently resolving.
func get_segment_turn_trigger_count(segment_index: int) -> int:
	return _layout.get_segment_turn_trigger_count(segment_index)


## Records that a tile card on this tile is activating during turn resolution.
func record_segment_trigger_for_tile(tile: BoardCell) -> void:
	var segment_index := get_segment_index(tile.coordinates)
	_layout.add_segment_turn_trigger(segment_index)


## Overlays every tile in a segment for event UI highlighting.
func highlight_event_segment(segment_index: int) -> void:
	clear_event_segment_highlight()
	if segment_index < 0:
		return

	var segments := _layout.build_segments()
	if segment_index >= segments.size():
		return
	for coords: Vector2i in segments[segment_index]:
		fading_sector_overlay_layer.set_cell(
			coords,
			OVERLAY_TILE_SOURCE_ID,
			OVERLAY_TILE_ATLAS_COORDS
		)
		_event_highlighted_coords.append(coords)


## Clears the event segment overlay stamped by highlight_event_segment().
func clear_event_segment_highlight() -> void:
	for coords: Vector2i in _event_highlighted_coords:
		fading_sector_overlay_layer.set_cell(coords, -1)
	_event_highlighted_coords.clear()


## Briefly lights a segment so the player can see where forwarded Energy or Mult landed.
func flash_segment_highlight(segment_index: int) -> void:
	_clear_flashed_segment_highlight()
	if segment_index < 0:
		return

	for cell: BoardCell in get_cells_in_segment(segment_index):
		var coords := cell.coordinates
		card_highlight_overlay_layer.set_cell(
			coords,
			CARD_HIGHLIGHT_SOURCE_ID,
			OVERLAY_TILE_ATLAS_COORDS
		)
		_flashed_segment_coords.append(coords)

	_flash_segment_generation += 1
	var generation := _flash_segment_generation
	var duration := SEGMENT_CREDIT_FLASH_DURATION / GameClock.game_speed
	GameClock.create_pauseable_timer(duration).timeout.connect(
		func() -> void:
			if generation != _flash_segment_generation:
				return
			_clear_flashed_segment_highlight()
	)


func _clear_flashed_segment_highlight() -> void:
	for coords: Vector2i in _flashed_segment_coords:
		if _card_highlight_still_needed(coords, true):
			continue
		card_highlight_overlay_layer.set_cell(coords, -1)
	_flashed_segment_coords.clear()


## Lights occupied tiles while a tile-target condiment is being aimed.
func set_condiment_target_highlights(coords: Array[Vector2i]) -> void:
	clear_condiment_target_highlights()
	_condiment_target_coords = coords.duplicate()
	card_highlight_overlay_layer.modulate = Color(0.55, 1.15, 0.85, 1.0)
	for cell in _condiment_target_coords:
		card_highlight_overlay_layer.set_cell(
			cell,
			OVERLAY_TILE_SOURCE_ID,
			OVERLAY_TILE_ATLAS_COORDS
		)


func clear_condiment_target_highlights() -> void:
	var previous := _condiment_target_coords.duplicate()
	_condiment_target_coords.clear()
	for cell: Vector2i in previous:
		if _card_highlight_still_needed(cell, false):
			continue
		card_highlight_overlay_layer.set_cell(cell, -1)
	_refresh_card_highlight_modulate()


## True while placement preview, a credit flash, inspect, or condiment aim still owns this overlay cell.
func _card_highlight_still_needed(
	coords: Vector2i,
	from_flash: bool,
	from_inspect: bool = false
) -> bool:
	if card_placement_handler != null and card_placement_handler.is_highlighting_coord(coords):
		return true
	if not from_flash and coords in _flashed_segment_coords:
		return true
	if not from_inspect and coords in _inspect_highlight_coords:
		return true
	if coords in _condiment_target_coords:
		return true
	if coords in _prep_move_coords:
		return true
	return false


## True while a credit flash, inspect, or condiment aim is lighting this tile.
func has_hovered_segment_highlight_at(coords: Vector2i) -> bool:
	return (
		coords in _flashed_segment_coords
		or coords in _inspect_highlight_coords
		or coords in _condiment_target_coords
	)


func _get_cell_trigger_order_index(current_tile: BoardCell) -> int:
	if query == null:
		return -1
	return query.trigger_index(current_tile)


## True when the next card in trigger order can be consumed in-sequence this turn.
func can_consume_next_tile_card_in_trigger_order(current_tile: BoardCell) -> bool:
	var cells := get_cells_in_trigger_order()
	var current_index := _get_cell_trigger_order_index(current_tile)
	if current_index == -1:
		return false

	# Every earlier card that will actually fire must have already activated this turn.
	for i in range(current_index):
		var prior_cell := cells[i]
		var prior_card := prior_cell.active_tile_card
		if prior_card == null or _is_bypassed_in_trigger_order(prior_cell):
			continue
		if not GameManager.has_tile_card_activated_this_turn(prior_card):
			return false

	for i in range(current_index + 1, cells.size()):
		var next_cell := cells[i]
		var next_card := next_cell.active_tile_card
		if next_card == null or _is_bypassed_in_trigger_order(next_cell):
			continue
		return not GameManager.has_tile_card_activated_this_turn(next_card)

	return false


## Returns the cell that currently holds the card, or null when it is not placed.
func get_cell_for_tile_card(card: TileCard) -> BoardCell:
	if query == null:
		return null
	return query.get_cell_for_card(card)


## Moves two placed cards onto each other's tiles without duplicating their resources.
func swap_placed_tile_cards(cell_a: BoardCell, cell_b: BoardCell) -> void:
	if cell_a == null or cell_b == null or cell_a == cell_b:
		return
	var card_a := cell_a.active_tile_card
	var card_b := cell_b.active_tile_card
	if card_a == null or card_b == null:
		return
	cell_a.remove_tile_card()
	cell_b.remove_tile_card()
	cell_a.restore_placed_tile_card(card_b)
	cell_b.restore_placed_tile_card(card_a)


## True when the card on from can move to the empty spot to: the spot takes it (Meals only on a home
## Meal slot), isn't blocked and the card isn't locked.
func can_move_placed_card_to(from: BoardCell, to: BoardCell) -> bool:
	if from == null or to == null or from == to or from.active_tile_card == null:
		return false
	if to.active_tile_card != null or to.is_placement_blocked():
		return false
	if NightManager.is_locked(from.coordinates) or NightManager.is_locked(to.coordinates):
		return false
	return from.active_tile_card.can_place_on_tile(to)


## Moves a placed card to an empty spot, keeping everything it carries. False when it can't.
func move_placed_tile_card(from: BoardCell, to: BoardCell) -> bool:
	if not can_move_placed_card_to(from, to):
		return false
	var card := from.active_tile_card
	from.remove_tile_card()
	to.restore_placed_tile_card(card)
	refresh_board_output_chips()
	StationManager.evaluate_station_types()
	return true


## Removes a placed card from its tile and cancels queued triggers targeting it.
func destroy_placed_tile_card(card: TileCard) -> void:
	turn_resolver.destroy_placed_tile_card(card)


## Queues extra card activations to resolve before the current tile flow continues.
func queue_tile_card_triggers(
	cards: Array[TileCard],
	activation_scales: Array[float] = [],
	source_cell: BoardCell = null,
	prepared_by_kitchenware: bool = false,
) -> int:
	return turn_resolver.queue_tile_card_triggers(cards, activation_scales, source_cell, -1, prepared_by_kitchenware)


## Runs callback after every trigger queued from source_cell resolves.
func run_after_trigger_link(source_cell: BoardCell, callback: Callable) -> void:
	turn_resolver.run_after_trigger_link(source_cell, callback)


#region Technique seat anchors
# The work lives in BoardTechniqueAnchors. These stay as the public entry points.

## Screen positions of the technique cells, pushed by the technique column UI. Empty on headless boards.
func set_technique_screen_centers(centers: Array[Vector2], float_points: Array[Vector2] = []) -> void:
	_technique_anchors.set_screen_centers(centers, float_points)


## Scene-global point under a technique slot where its Flavour, Mult, xMult and Gold payouts float.
func get_technique_float_anchor_global(slot_index: int, station_index: int) -> Vector2:
	return _technique_anchors.get_float_anchor_global(slot_index, station_index)


## Map-local center of the technique cell linked to a station.
func get_technique_anchor_local(segment_index: int) -> Vector2:
	return _technique_anchors.get_anchor_local(segment_index)


## Scene-global center of a technique cell, for floating text.
func get_technique_anchor_global(segment_index: int) -> Vector2:
	return to_global(get_technique_anchor_local(segment_index))


## Bolt from a technique cell to the spot its effect just reached.
func play_technique_bolt(segment_index: int, target: BoardCell) -> void:
	_technique_anchors.play_bolt(segment_index, target)

#endregion


## Scene-global point where a Station's own payouts (Technique Flavour, Mult and Gold) float up:
## its badge at the end of the row, or its first spot when badges are not built.
func get_segment_float_anchor_global(segment_index: int) -> Vector2:
	if segment_index >= 0 and segment_index < _station_badges.size():
		var badge := _station_badges[segment_index]
		if is_instance_valid(badge) and badge.visible:
			return to_global(badge.position + badge.size * 0.5)
	var first := _layout.get_first_tile_coords_in_segment(segment_index)
	if first == Vector2i(-1, -1):
		return global_position
	return floating_text_position_for_cell(first)


## Scene-global center of a cell. Callers convert this to screen space for CanvasLayer floats.
func floating_text_position_for_cell(coords: Vector2i) -> Vector2:
	return to_global(base_layer.map_to_local(coords))


## World-space center of the generated cells.
func get_map_world_center() -> Vector2:
	if map_data.is_empty():
		return global_position
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	var half := Vector2(CELL_TEXTURE_SIZE) * 0.5
	for coords: Vector2i in map_data.keys():
		var center := to_global(base_layer.map_to_local(coords))
		min_p = min_p.min(center - half)
		max_p = max_p.max(center + half)
	return (min_p + max_p) * 0.5


## Keep the board centered on world origin so a camera at (0, 0) frames it.
## Extra shift comes from this node's scene position.
func _center_map_on_origin() -> void:
	if not _scene_position_cached:
		_scene_position = position
		_scene_position_cached = true
	position = Vector2.ZERO
	global_position -= get_map_world_center()
	position += _scene_position


## Show floating text at a scene-global position on the current scene.
func create_floating_text(
	pos: Vector2,
	text: String,
	color: Color = Color.WHITE,
	icon: Texture2D = null,
	target_icon: Texture2D = null,
	garnished: bool = false,
	multiplicative: bool = false,
	in_place: bool = false
) -> void:
	turn_resolver.create_floating_text(pos, text, color, icon, target_icon, garnished, multiplicative, in_place)


## Flies an effect icon (Garnish, Retrigger) from one scene-global position to another. Pass the
## target BoardCell so a Garnish badge appears when the icon lands.
func create_effect_flight(from_pos: Vector2, to_pos: Vector2, icon: Texture2D, target_cell: BoardCell = null) -> void:
	turn_resolver.create_effect_flight(from_pos, to_pos, icon, target_cell)


## True while a hand card is snapping onto a cell and has not committed yet.
func is_card_placement_in_progress() -> bool:
	return card_placement_handler != null and card_placement_handler.is_placement_in_progress()


## Resolves every placed card in trigger order when the player ends the turn.
func on_turn_ended() -> void:
	await turn_resolver.resolve_turn()


#region Run save / load and playtest lookahead
# The work lives in BoardSaveData and BoardLookahead. These stay as the public entry points.

func capture_map_state() -> Dictionary:
	return _save_data.capture_map_state()


func restore_map_state(state: Dictionary) -> void:
	_save_data.restore_map_state(state)


func refresh_hour_results_ui() -> void:
	_emit_hour_results_changed(0)


## A restore starts from a clear overlay.
func clear_disabled_overlay() -> void:
	disabled_tile_overlay_layer.clear()


## In-place board snapshot for the playtest bot's what-if Hours.
func capture_playtest_snapshot() -> Dictionary:
	return _lookahead.capture_playtest_snapshot()


func restore_playtest_snapshot(snapshot: Dictionary) -> void:
	_lookahead.restore_playtest_snapshot(snapshot)

#endregion
