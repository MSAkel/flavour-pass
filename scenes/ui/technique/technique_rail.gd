class_name TechniqueRail
extends Control

## Technique row at the top center of the screen, in seat order. Slots are not tied to Station rows.
## Drag a technique member onto another slot to move or swap it. Click one to open its Sell button.
## Sits after the merchant in the tree, and takes the merchant's z_index while the shop is open,
## so technique are drawn on the shop's layer and stay usable there.
## The slots, their row and the drag ghost live in technique_rail.tscn.

const LOCKED_MESSAGE := GameTerms.TECHNIQUES + " are locked"

@export var fade_duration := 0.3

@onready var _tile_panel: TilePanel = get_node_or_null("../TerrainTileUI")
@onready var _merchant: Control = get_node_or_null("../Merchant")
@onready var _night_panel: Control = get_node_or_null("../NightPanel")
@onready var _slot_column: Control = %Slots
@onready var _ghost: TechniqueSlot = %Ghost
@onready var _sell_prompt: SellPrompt = %SellPrompt
## z_index from the scene, used whenever the merchant is not open.
@onready var _rest_z_index := z_index

var _slots: Array[TechniqueSlot] = []
var _tile_map: Board
# False while a full-screen overlay such as the Day summary covers the run.
var _shown := true
var _fade_tween: Tween
var _drag_slot := -1
# Shelf card a just-bought technique member flies in from. Consumed by the next technique_added.
var _arrival_origin := Rect2()
var _has_arrival_origin := false
# Where the dragged technique was released, so its landing starts from the cursor.
var _drop_origin := Vector2.ZERO
var _has_drop_origin := false
# Controller: focused slot, and the slot of the technique member being carried (-1 when none).
var _controller_focus := -1
var _controller_held := -1
# Drag ghost motion, matching a dragged hand card (CardPlacementHandler's GHOST_* constants):
# it pops in, trails the cursor, leans into horizontal travel and bobs.
var _ghost_position := Vector2.ZERO
var _ghost_tilt := 0.0
var _ghost_float_time := 0.0
var _ghost_pickup_scale := 1.0
var _pickup_tween: Tween


func _ready() -> void:
	# _process only moves the drag ghost.
	set_process(false)
	add_to_group("technique_rail")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in _slot_column.get_children():
		var slot := child as TechniqueSlot
		if slot == null:
			continue
		assert(slot.slot_index == _slots.size(), "Technique slots must be in slot_index order")
		slot.drag_started.connect(_on_slot_drag_started)
		slot.clicked.connect(_on_slot_clicked)
		slot.hover_changed.connect(_on_slot_hover_changed)
		_slots.append(slot)
	if _slots.size() != TechniqueManager.SLOT_COUNT:
		push_error("TechniqueRail has %d slots, TechniqueManager expects %d" % [_slots.size(), TechniqueManager.SLOT_COUNT])
	_ghost.configure_as_ghost()
	_sell_prompt.sell_requested.connect(_on_sell_requested)

	EventBus.technique_roster_changed.connect(_on_roster_changed)
	EventBus.technique_added.connect(_on_technique_added)
	EventBus.technique_moved.connect(_on_technique_moved)
	EventBus.technique_effect_triggered.connect(_on_technique_effect_triggered)
	EventBus.turn_ended.connect(_on_turn_ended)
	UiManager.active_panel_changed.connect(_on_active_panel_changed)
	get_viewport().size_changed.connect(_layout)
	_slot_column.sort_children.connect(_layout)
	_refresh()
	# Sibling HUD nodes and the map finish their own layout after this node is ready.
	_layout.call_deferred()


func _process(delta: float) -> void:
	if _drag_slot >= 0:
		_ghost_float_time += delta
		_update_ghost_motion(delta)
		_update_drop_targets()


func _input(event: InputEvent) -> void:
	if _drag_slot < 0:
		return
	if event.is_action_pressed("ui_cancel"):
		_cancel_drag()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton:
		return
	# Right click puts the technique member back in its slot.
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_cancel_drag()
		get_viewport().set_input_as_handled()
		return
	if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_finish_drop()
		# Leave this mouse-up unhandled. The slot Control that took the press must
		# still see the release, or Viewport keeps GUI mouse focus on the column.


## Merchant calls this right before seating a bought technique member so it flies in from the shelf.
func set_next_arrival_origin(shelf_rect: Rect2) -> void:
	_arrival_origin = shelf_rect
	_has_arrival_origin = true


func _refresh() -> void:
	for i in _slots.size():
		_slots[i].set_technique(TechniqueManager.get_technique(i))
		_slots[i].set_lifted(_drag_slot == i)


#region --- Layout ---

func _layout() -> void:
	# The row may move, so a Sell button below a slot would be left behind.
	_sell_prompt.close()
	if not is_instance_valid(_tile_map):
		_tile_map = _find_tile_map()
	var centers: Array[Vector2] = []
	var float_points: Array[Vector2] = []
	for slot: TechniqueSlot in _slots:
		centers.append(slot.get_global_center())
		float_points.append(slot.get_global_float_point())
	if not _slots.is_empty():
		_ghost.size = _slots[0].size
	# Bolts and payout text start at the Technique, so the board needs to know where each one is.
	if _tile_map != null:
		_tile_map.set_technique_screen_centers(centers, float_points)


## Technique stay up for the run, the Night, the merchant and the card pick. Every other overlay hides them.
## In the merchant they share its z_index. Being after it in the tree, they draw over its backdrop.
func _on_active_panel_changed(panel: Control) -> void:
	_sell_prompt.close()
	var over_merchant := panel != null and is_instance_valid(panel) and panel == _merchant
	z_index = _merchant.z_index if over_merchant else _rest_z_index
	var shown := panel == null or not is_instance_valid(panel) or panel == _merchant \
		or panel == _night_panel or panel is CardSelectionUI
	if shown == _shown:
		return
	_shown = shown
	if not shown:
		_cancel_drag()
		_hide_inspect()
	for slot: TechniqueSlot in _slots:
		slot.set_interactive(shown)
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	var target_alpha := 1.0 if shown else 0.0
	if PlaytestContext.skip_presentation:
		modulate.a = target_alpha
		return
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "modulate:a", target_alpha, fade_duration)

#endregion --- Layout ---


#region --- Drag and drop ---

func _on_slot_drag_started(index: int) -> void:
	if _drag_slot >= 0 or not _shown:
		return
	var technique := TechniqueManager.get_technique(index)
	if technique == null:
		return
	if not TechniqueManager.can_rearrange():
		_slots[index].play_reject()
		_show_message(index, LOCKED_MESSAGE)
		return
	_drag_slot = index
	set_process(true)
	_sell_prompt.close()
	_hide_inspect()
	AudioManager.play_sfx(UISounds.CONDIMENT_GRAB)
	_ghost.set_technique(technique)
	_ghost.modulate = Color.WHITE
	_ghost.show()
	_start_ghost_motion()
	_refresh()
	EventBus.technique_drag_started.emit(index)


func _ghost_target_position() -> Vector2:
	return get_global_mouse_position() - _ghost.size * 0.5


func _start_ghost_motion() -> void:
	_kill_pickup_tween()
	_ghost_float_time = 0.0
	_ghost_tilt = 0.0
	_ghost_position = _ghost_target_position()
	_ghost_pickup_scale = 1.0
	if not PlaytestContext.skip_presentation:
		_ghost_pickup_scale = CardPlacementHandler.GHOST_PICKUP_START_SCALE
		_pickup_tween = create_tween()
		_pickup_tween.tween_property(
			self, "_ghost_pickup_scale", 1.0, CardPlacementHandler.GHOST_PICKUP_DURATION
		).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_update_ghost_motion(0.0)


## Trails the ghost behind the cursor with a little lag, lean and bob, like a dragged hand card.
func _update_ghost_motion(delta: float) -> void:
	var previous_x := _ghost_position.x
	_ghost_position = _ghost_position.lerp(
		_ghost_target_position(), 1.0 - exp(-CardPlacementHandler.GHOST_FOLLOW_SPEED * delta)
	)
	if delta > 0.0:
		var max_tilt := deg_to_rad(CardPlacementHandler.GHOST_MAX_TILT_DEGREES)
		var target_tilt := clampf(
			(_ghost_position.x - previous_x) / delta * CardPlacementHandler.GHOST_TILT_PER_SPEED,
			-max_tilt,
			max_tilt
		)
		_ghost_tilt = lerpf(
			_ghost_tilt, target_tilt, 1.0 - exp(-CardPlacementHandler.GHOST_TILT_SPEED * delta)
		)
	var wave := sin(_ghost_float_time * TAU * CardPlacementHandler.GHOST_FLOAT_HZ)
	_ghost.global_position = _ghost_position + Vector2(
		0.0,
		CardPlacementHandler.GHOST_LIFT_OFFSET + wave * CardPlacementHandler.GHOST_FLOAT_AMPLITUDE
	)
	_ghost.set_drag_pose(
		_ghost_tilt,
		(1.0 + wave * CardPlacementHandler.GHOST_FLOAT_SCALE_PULSE) * _ghost_pickup_scale
	)


func _kill_pickup_tween() -> void:
	if _pickup_tween != null and _pickup_tween.is_valid():
		_pickup_tween.kill()
	_pickup_tween = null


func _slot_under_mouse() -> int:
	var mouse := get_global_mouse_position()
	for i in _slots.size():
		if _slots[i].get_global_rect().has_point(mouse):
			return i
	return -1


func _update_drop_targets() -> void:
	var target := _slot_under_mouse()
	for i in _slots.size():
		_slots[i].set_drop_target(i == target and i != _drag_slot)


func _clear_drop_targets() -> void:
	for slot: TechniqueSlot in _slots:
		slot.set_drop_target(false)


func _finish_drop() -> void:
	var source := _drag_slot
	if source < 0:
		return
	var target := _slot_under_mouse()
	# The ghost trails the cursor, so the landing starts where the ghost is drawn.
	_drop_origin = _ghost.get_global_center()

	if target >= 0 and target != source:
		_has_drop_origin = true
		_end_drag()
		if not TechniqueManager.move_technique(source, target):
			_has_drop_origin = false
			_slots[source].play_travel_from(_drop_origin)
		return

	# Released over its own cell or over nothing. Glide back home.
	_end_drag()
	_slots[source].play_travel_from(_drop_origin)


func _cancel_drag() -> void:
	var source := _drag_slot
	if source < 0:
		return
	var from := _ghost.get_global_center()
	_end_drag()
	_slots[source].play_travel_from(from)


## Clears drag state. The roster is unchanged, so the source cell shows its technique member again.
func _end_drag() -> void:
	if _drag_slot >= 0 and _drag_slot < _slots.size():
		_slots[_drag_slot].clear_press()
	_drag_slot = -1
	set_process(false)
	_kill_pickup_tween()
	_ghost.reset_drag_pose()
	_ghost.hide()
	_clear_drop_targets()
	_refresh()
	EventBus.technique_drag_ended.emit()
	EventBus.tooltip_hover_refresh_requested.emit()


#endregion --- Drag and drop ---


#region --- Selling ---

## A click opens the Sell button beside the technique member. A second click on it closes the button.
func _on_slot_clicked(index: int) -> void:
	if _drag_slot >= 0 or not _shown:
		return
	var technique := TechniqueManager.get_technique(index)
	if technique == null:
		return
	if _sell_prompt.shown_index() == index:
		_sell_prompt.close()
		return
	if not TechniqueManager.can_rearrange():
		_slots[index].play_reject()
		_show_message(index, LOCKED_MESSAGE)
		return
	_sell_prompt.show_for(
		index, _slots[index].get_global_rect(), technique.get_sell_value(), SellPrompt.Placement.BELOW
	)


func _on_sell_requested(index: int) -> void:
	var technique := TechniqueManager.get_technique(index)
	if technique == null:
		return
	if TechniqueManager.sell_technique(index) < 0:
		_slots[index].play_reject()
		_show_message(index, LOCKED_MESSAGE)
		return
	AudioManager.play_sfx(UISounds.GOLD_GAINED)
	_hide_inspect()
	# The cell is empty now. A ghost of the sold technique member shrinks away where it sat.
	_ghost.set_technique(technique)
	_ghost.modulate = Color.WHITE
	_ghost.global_position = _slots[index].global_position
	_ghost.show()
	_ghost.play_sell_into(_slots[index].get_global_center(), func() -> void:
		_ghost.hide()
		EventBus.tooltip_hover_refresh_requested.emit()
	)

#endregion --- Selling ---


#region --- Roster feedback ---

func _on_roster_changed() -> void:
	_sell_prompt.close()
	_refresh()


func _on_technique_added(slot: int) -> void:
	_refresh()
	if slot < 0 or slot >= _slots.size():
		return
	if _has_arrival_origin:
		_has_arrival_origin = false
		_slots[slot].play_arrival(_arrival_origin.get_center())
		return
	_slots[slot].play_travel_from(_slots[slot].get_global_center())


## Both cells already hold their new technique. Each one travels in from where it used to be.
func _on_technique_moved(from_slot: int, to_slot: int) -> void:
	_refresh()
	var from_center := _slots[from_slot].get_global_center()
	var to_center := _slots[to_slot].get_global_center()
	# The moved technique lands from the cursor after a drag, or from its old cell otherwise.
	var moved_origin := _drop_origin if _has_drop_origin else from_center
	var moved_bulge := 0.0 if _has_drop_origin else TechniqueSlot.TRAVEL_BULGE
	_has_drop_origin = false
	_slots[to_slot].play_travel_from(moved_origin, moved_bulge, true)
	# A displaced technique bows the other way so the two pass side by side.
	if TechniqueManager.get_technique(from_slot) != null:
		_slots[from_slot].play_travel_from(to_center, TechniqueSlot.TRAVEL_BULGE)


func _on_technique_effect_triggered(slot: int) -> void:
	if slot < 0 or slot >= _slots.size():
		return
	_slots[slot].play_effect_pulse(TechniqueManager.resolve_effect_at(slot))


func _on_turn_ended() -> void:
	_sell_prompt.close()
	_cancel_drag()
	_cancel_controller_hold()
	_hide_inspect()

#endregion --- Roster feedback ---


#region --- Inspect ---

func _on_slot_hover_changed(index: int, hovered: bool) -> void:
	if _tile_panel == null or _drag_slot >= 0:
		return
	var technique := TechniqueManager.get_technique(index)
	if not hovered or technique == null:
		_hide_inspect()
		return
	_show_inspect(index)


func _show_inspect(index: int) -> void:
	var technique := TechniqueManager.get_technique(index)
	if _tile_panel == null or technique == null:
		return
	_tile_panel.show_card(
		technique,
		_slots[index].get_global_rect(),
	)


func _hide_inspect() -> void:
	if _tile_panel == null:
		return
	for i in _slots.size():
		_tile_panel.hide_card(TechniqueManager.get_technique(i))


func _show_message(index: int, text: String) -> void:
	EventBus.toggle_tooltip.emit(true, text, _slots[index].get_global_rect())

#endregion --- Inspect ---


#region --- Controller ---

## Focus moves left and right along the row. Confirm picks a technique member up, confirm again drops it.
## The controller's Sell button sells the carried or focused technique member.
func ensure_controller_focus() -> void:
	_move_controller_focus_to(maxi(_controller_focus, 0))


func clear_controller_focus() -> void:
	_cancel_controller_hold()
	_controller_focus = -1
	_apply_controller_focus_visual()
	_hide_inspect()


func move_controller_focus(direction: int) -> void:
	_move_controller_focus_to(0 if _controller_focus < 0 else _controller_focus + direction)


## False while a full-screen overlay hides the column.
func is_shown() -> bool:
	return _shown


func is_controller_holding() -> bool:
	return _controller_held >= 0


## Slot the Sell button acts on: the carried technique member, else the focused one. -1 when empty.
func get_controller_sell_slot() -> int:
	var slot := _controller_held if _controller_held >= 0 else _controller_focus
	return slot if TechniqueManager.get_technique(slot) != null else -1


func get_slot_global_rect(slot: int) -> Rect2:
	if slot < 0 or slot >= _slots.size():
		return Rect2()
	return _slots[slot].get_global_rect()


func activate_controller_focus() -> void:
	if _controller_focus < 0 or not _shown:
		return
	if _controller_held < 0:
		if TechniqueManager.get_technique(_controller_focus) == null:
			return
		if not TechniqueManager.can_rearrange():
			_slots[_controller_focus].play_reject()
			_show_message(_controller_focus, LOCKED_MESSAGE)
			return
		_controller_held = _controller_focus
		AudioManager.play_sfx(UISounds.CONDIMENT_GRAB)
		EventBus.technique_drag_started.emit(_controller_held)
		_apply_controller_focus_visual()
		_announce_controller_focus()
		return

	var source := _controller_held
	var target := _controller_focus
	_controller_held = -1
	EventBus.technique_drag_ended.emit()
	if target != source:
		TechniqueManager.move_technique(source, target)
	_apply_controller_focus_visual()
	_announce_controller_focus()


## Back puts the carried technique member down where it was. True when there was one to put down.
func cancel_controller_hold() -> bool:
	if _controller_held < 0:
		return false
	_cancel_controller_hold()
	_announce_controller_focus()
	return true


## Sells the carried or focused technique member, and flies its ghost into the Sell panel.
func sell_controller_target() -> bool:
	var slot := get_controller_sell_slot()
	var sell_panel := _find_sell_panel()
	if slot < 0 or sell_panel == null:
		return false
	var technique := TechniqueManager.get_technique(slot)
	_cancel_controller_hold()
	if not sell_panel.sell_technique(slot):
		_slots[slot].play_reject()
		_show_message(slot, LOCKED_MESSAGE)
		return false
	_hide_inspect()
	_ghost.set_technique(technique)
	_ghost.modulate = Color.WHITE
	_ghost.global_position = _slots[slot].global_position
	_ghost.show()
	_ghost.play_sell_into(sell_panel.get_global_rect().get_center(), func() -> void:
		_ghost.hide()
	)
	_announce_controller_focus()
	return true


func _cancel_controller_hold() -> void:
	if _controller_held < 0:
		return
	_controller_held = -1
	EventBus.technique_drag_ended.emit()
	_apply_controller_focus_visual()


func _move_controller_focus_to(index: int) -> void:
	if _slots.is_empty():
		return
	var previous := _controller_focus
	_controller_focus = clampi(index, 0, _slots.size() - 1)
	_apply_controller_focus_visual()
	if _controller_focus != previous:
		AudioManager.play_ui_hover()
	_announce_controller_focus()


func _apply_controller_focus_visual() -> void:
	for i in _slots.size():
		_slots[i].set_controller_focused(i == _controller_focus)
		_slots[i].set_lifted(i == _drag_slot or i == _controller_held)
		_slots[i].set_drop_target(_controller_held >= 0 and i == _controller_focus and i != _controller_held)


func _announce_controller_focus() -> void:
	_hide_inspect()
	EventBus.toggle_tooltip.emit(false, "", Rect2())
	if _controller_focus < 0:
		return
	if _controller_held < 0:
		_show_inspect(_controller_focus)
		return
	var held := TechniqueManager.get_technique(_controller_held)
	if held != null and _controller_focus != _controller_held:
		_show_message(_controller_focus, "Move %s here" % held.name)

#endregion --- Controller ---


func _find_sell_panel() -> CardSellPanel:
	return get_tree().get_first_node_in_group("card_sell_panel") as CardSellPanel


func _find_tile_map() -> Board:
	# board_group is also on a child TileMapLayer. Skip anything that is not the map.
	for node in get_tree().get_nodes_in_group("board_group"):
		var tile_map := node as Board
		if tile_map != null:
			return tile_map
	return null
