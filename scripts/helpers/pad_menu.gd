class_name PadMenu
extends RefCounted

## The pad hooks a menu gives InputManager and GamepadGameplayController. A menu calls
## PadMenu.register(self, ...) in _ready instead of joining InputManager.MENU_GROUP by hand; every hook
## is optional. Kept as metadata on the menu, so it goes away with the menu.

const META := &"pad_menu"

## Puts focus on the menu's default control. Empty: InputManager focuses the first focusable one.
var focus_default: Callable
## -> bool: the menu wants the pad right now. Empty: whenever it is visible.
var is_active: Callable
## -> ScrollContainer: what the right stick scrolls. Empty: the one around focus.
var scroll_target: Callable
## -> bool: the menu is hidden so the player can look at the board.
var is_board_view_active: Callable
## (active: bool): shows or hides that board view.
var set_board_view: Callable


static func register(
	menu: Control,
	focus_default_hook := Callable(),
	is_active_hook := Callable(),
	scroll_target_hook := Callable(),
	board_view_active_hook := Callable(),
	set_board_view_hook := Callable(),
) -> void:
	var hooks := PadMenu.new()
	hooks.focus_default = focus_default_hook
	hooks.is_active = is_active_hook
	hooks.scroll_target = scroll_target_hook
	hooks.is_board_view_active = board_view_active_hook
	hooks.set_board_view = set_board_view_hook
	menu.add_to_group(InputManager.MENU_GROUP)
	menu.set_meta(META, hooks)


## The hooks menu registered, or null when it never did.
static func of(menu: Node) -> PadMenu:
	if menu == null or not menu.has_meta(META):
		return null
	return menu.get_meta(META) as PadMenu
