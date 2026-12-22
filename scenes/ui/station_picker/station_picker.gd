class_name StationPicker
extends PanelContainer

## Prep's list of Station types, opened beside a Station badge by a click on it (or the pad's Y):
## "No station", then every type with its setup, how much of it the row holds and its level. Picking a
## line sets the row's type (StationManager.set_station_type) and closes the list. A click outside,
## Esc or B, a right click, a card being picked up or the end of Prep closes it with no change; the
## same badge again closes it and another badge moves it there.
## Opens on EventBus.station_picker_requested. While it is open, badges show no tooltip.
## Sits after PauseMenu in main_ui.tscn, so Esc reaches it first.

const GROUP := &"station_picker"

@export var row_scene: PackedScene

var _segment := -1
## Bumped by every open and close, so an open that is still measuring can tell it is stale.
var _request := 0

@onready var _rows: VBoxContainer = %Rows


func _ready() -> void:
	add_to_group(GROUP)
	# The Board and the Hand read clicks in _input: keep them off a click on the list.
	add_to_group(UiManager.BOARD_INPUT_BLOCKER_GROUP)
	PadMenu.register(self, focus_default)
	EventBus.station_picker_requested.connect(_on_requested)
	EventBus.card_drag_started.connect(func(_card: CardUI) -> void: close())
	EventBus.prep_ended.connect(close)
	EventBus.run_state_loaded.connect(close)
	hide()


## The open picker, or null when it is closed (or the scene has none).
static func find_open(tree: SceneTree) -> StationPicker:
	var picker := tree.get_first_node_in_group(GROUP) as StationPicker
	return picker if picker != null and picker.visible else null


func _process(_delta: float) -> void:
	# Prep can also end without its signal (a debug Day completion).
	if visible and not RoundFlow.is_in_prep():
		close()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_game"):
		close()
		get_viewport().set_input_as_handled()
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	if click.button_index == MOUSE_BUTTON_RIGHT:
		close()
	elif click.button_index == MOUSE_BUTTON_LEFT and not get_global_rect().has_point(click.position):
		# A badge toggles or moves the list itself (_on_requested).
		if not _is_on_badge(click.position):
			close()


func _is_on_badge(point: Vector2) -> bool:
	var board := StationManager.get_board()
	if board == null:
		return false
	for segment in board.get_segment_count():
		if board.get_station_badge_screen_rect(segment).has_point(point):
			return true
	return false


## cards are the row's regular-spot cards.
func _on_requested(segment_index: int, cards: Array[TileCard], element_rect: Rect2) -> void:
	if visible and segment_index == _segment:
		close()
		return
	if not RoundFlow.is_in_prep() or RoundFlow.is_choosing_meal():
		return
	_request += 1
	var request := _request
	_segment = segment_index
	_fill(cards)
	# The rows only know their height after a layout pass, so lay out unseen first.
	modulate.a = 0.0
	show()
	if InputManager.is_using_gamepad():
		focus_default()
	for _frame in 2:
		await get_tree().process_frame
		if request != _request:
			return
		reset_size()
	StationMenu.place_beside(self, element_rect)
	modulate.a = 1.0


func close() -> void:
	_request += 1
	_segment = -1
	hide()


func _fill(cards: Array[TileCard]) -> void:
	var types: Array[StationType] = [null]
	types.append_array(StationManager.get_station_types())
	while _rows.get_child_count() < types.size():
		var row := row_scene.instantiate() as StationPickerRow
		_rows.add_child(row)
		row.picked.connect(_on_picked)
	for index in types.size():
		var station_type := types[index]
		var taken := station_type != null and StationManager.is_type_taken(station_type.id, _segment)
		(_rows.get_child(index) as StationPickerRow).setup(station_type, cards, taken)
	_link_focus()


## The pad's up and down walk the lines that can be picked, wrapping, and never leave the list.
func _link_focus() -> void:
	var buttons: Array[Button] = []
	for row: StationPickerRow in _rows.get_children():
		if row.can_pick():
			buttons.append(row.button)
	for index in buttons.size():
		var button := buttons[index]
		var above := button.get_path_to(buttons[posmod(index - 1, buttons.size())])
		var below := button.get_path_to(buttons[posmod(index + 1, buttons.size())])
		button.focus_neighbor_top = above
		button.focus_previous = above
		button.focus_neighbor_bottom = below
		button.focus_next = below
		button.focus_neighbor_left = NodePath(".")
		button.focus_neighbor_right = NodePath(".")


## InputManager menu hook: starts on the row's current type.
func focus_default() -> void:
	var current := StationManager.get_station_type_id(_segment)
	for row: StationPickerRow in _rows.get_children():
		if row.type_id == current:
			row.button.grab_focus()
			return


func _on_picked(type_id: String) -> void:
	var segment := _segment
	close()
	if StationManager.set_station_type(segment, type_id):
		AudioManager.play_sfx(UISounds.CLICK)
