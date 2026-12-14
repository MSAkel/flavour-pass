class_name NightCardActions
extends PanelContainer

## The Night's Lock button, opened above a board card when it is clicked (NightManager.card_picked).
## One press locks or unlocks that card and closes it. Meals can't be locked (they stay on the board
## anyway), so it never opens on one. Lives in the Night panel.

const GROUP := &"night_card_actions"
## Gap between the buttons and the card they sit above.
const CARD_GAP := 6.0

@onready var _lock_button: Button = %LockButton

var _coords := NightManager.NO_SPOT


func _ready() -> void:
	hide()
	add_to_group(GROUP)
	PadMenu.register(self, focus_default)
	_lock_button.pressed.connect(_on_lock_pressed)
	NightManager.card_picked.connect(_on_card_picked)
	visibility_changed.connect(_on_visibility_changed)


## True while the mouse is over the buttons (Board leaves those clicks to them).
func has_mouse() -> bool:
	return is_visible_in_tree() and get_global_rect().has_point(get_global_mouse_position())


## InputManager menu hook.
func focus_default() -> void:
	if not visible:
		return
	if not _lock_button.disabled:
		_lock_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


func _on_card_picked(coords: Vector2i) -> void:
	_coords = coords
	var cell := _cell()
	if cell == null or not RoundFlow.is_in_night():
		hide()
		return
	_refresh()
	show()
	reset_size()
	_place.call_deferred()
	if InputManager.is_using_gamepad():
		focus_default.call_deferred()


func _refresh() -> void:
	var locked := NightManager.is_locked(_coords)
	_lock_button.text = "Unlock" if locked else "Lock"
	_lock_button.disabled = not locked and NightManager.locks_left() <= 0
	_lock_button.tooltip_text = "No locks left tonight" if _lock_button.disabled else ""


## Centred above the card, kept on screen; below it when there is no room above.
func _place() -> void:
	var board := StationManager.get_board()
	if board == null or not visible:
		return
	reset_size()
	# Worked out in viewport pixels (where the board reports its tiles), then taken into this
	# panel's canvas, so a scaled or offset UI layer doesn't move it off the card.
	var to_viewport := get_global_transform_with_canvas() * get_global_transform().affine_inverse()
	var card := board.get_tile_screen_rect(_coords)
	var screen := get_viewport_rect()
	var box := to_viewport.basis_xform(size).abs()
	var spot := Vector2(card.get_center().x - box.x * 0.5, card.position.y - box.y - CARD_GAP)
	if spot.y < screen.position.y:
		spot.y = card.end.y + CARD_GAP
	spot.x = clampf(spot.x, screen.position.x, screen.end.x - box.x)
	global_position = to_viewport.affine_inverse() * spot


func _on_lock_pressed() -> void:
	if NightManager.toggle_lock(StationManager.get_board(), _coords):
		AudioManager.play_sfx(UISounds.CLICK)
	_close()


func _close() -> void:
	NightManager.pick_card(StationManager.get_board(), NightManager.NO_SPOT)
	hide()


## The Night panel closed (Night confirmed, a load): drop the pick with it.
func _on_visibility_changed() -> void:
	if not is_visible_in_tree() and NightManager.picked_coords != NightManager.NO_SPOT:
		NightManager.pick_card(StationManager.get_board(), NightManager.NO_SPOT)


func _cell() -> BoardCell:
	var board := StationManager.get_board()
	if board == null or _coords == NightManager.NO_SPOT:
		return null
	var cell := board.map_data.get(_coords) as BoardCell
	return cell if NightManager.can_lock(cell) else null
