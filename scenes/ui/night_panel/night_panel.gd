extends Control

## The Night screen (Fresh Board Each Day): after the Day's last cook and before the reward screen.
## The board stays in view. Confirming hands back to RoundFlow (notify_night_confirmed).

## Lock counter. Player-facing text.
const LOCKS_FORMAT := "Locks: %d of %d"

@onready var _confirm_button: Button = %ConfirmButton
@onready var _locks_label: Label = %LocksLabel
@onready var _upgrade_label: Label = %UpgradeLabel
@onready var _levels_label: Label = %LevelsLabel
@onready var _lock_mode_button: Button = %LockModeButton
@onready var _upgrade_mode_button: Button = %UpgradeModeButton
@onready var _board_button: Button = %BoardButton

var _board_view := false


func _ready() -> void:
	hide()
	add_to_group("run_night_panel")
	PadMenu.register(self, focus_default, _is_pad_active, Callable(), is_board_view_active, set_board_view)
	_board_button.pressed.connect(set_board_view.bind(true))
	UiManager.show_night_panel.connect(_on_show)
	EventBus.run_state_loaded.connect(hide)
	_confirm_button.pressed.connect(_on_confirm_pressed)
	NightManager.locks_changed.connect(_refresh_locks)
	NightManager.upgrade_changed.connect(_refresh_upgrade)
	NightManager.mode_changed.connect(_refresh_mode)
	_lock_mode_button.pressed.connect(NightManager.set_mode.bind(NightManager.Mode.LOCK))
	_upgrade_mode_button.pressed.connect(NightManager.set_mode.bind(NightManager.Mode.UPGRADE))


func _on_show() -> void:
	if PlaytestContext.skip_presentation:
		return
	UiManager.show_panel(self)
	_board_view = false
	_refresh_board_button()
	_refresh_locks()
	_refresh_upgrade()
	_refresh_mode()
	call_deferred("focus_default")


## InputManager menu hook.
func focus_default() -> void:
	if visible:
		_confirm_button.grab_focus()


func _on_confirm_pressed() -> void:
	if not RoundFlow.is_in_night():
		return
	hide()
	RoundFlow.notify_night_confirmed()


func _refresh_locks() -> void:
	_locks_label.text = LOCKS_FORMAT % [NightManager.locked_coords.size(), NightManager.lock_limit()]
	var typed := false
	for seg in StationManager.get_station_count():
		typed = typed or StationManager.get_station_type(seg) != null
	if not typed:
		_levels_label.text = "Free Station levels: set a Station's type in Prep to give it levels"
	elif NightManager.free_levels_left > 0:
		_levels_label.text = "Free Station levels: %d left (+1 Level under a Station)" % NightManager.free_levels_left
	else:
		_levels_label.text = "Free Station levels: all given"



func _refresh_upgrade() -> void:
	var board := StationManager.get_board()
	var cell: BoardCell = (board.map_data.get(NightManager.upgrade_coords) as BoardCell) if board != null else null
	if cell == null or cell.active_tile_card == null:
		_upgrade_label.text = "Upgrade: none picked"
	else:
		_upgrade_label.text = "Upgrade: %s turns premium" % cell.active_tile_card.name


func _refresh_mode() -> void:
	_lock_mode_button.set_pressed_no_signal(NightManager.mode == NightManager.Mode.LOCK)
	_upgrade_mode_button.set_pressed_no_signal(NightManager.mode == NightManager.Mode.UPGRADE)


#region Pad

## With a controller the panel takes the pad first; "Go to the board" hands it to the board
## (GamepadGameplayController: A clicks a spot, Y works the row), B brings it back. Like the
## Merchant's board view.
func _is_pad_active() -> bool:
	return visible and not _board_view


func is_board_view_active() -> bool:
	return visible and _board_view


func set_board_view(active: bool) -> void:
	if not visible or active == _board_view:
		return
	_board_view = active
	AudioManager.play_sfx(UISounds.CLICK)
	if not active:
		focus_default.call_deferred()


func _refresh_board_button() -> void:
	_board_button.visible = InputManager.is_using_gamepad()

#endregion
