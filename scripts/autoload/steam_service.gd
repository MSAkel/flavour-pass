extends Node

## Starts Steam when the game launches and stays silent when Steam isn't there (no client, no
## GodotSteam binary for this platform, or a headless run: CI, the bot, fuzz).
##
## The GodotSteam singleton is reached through Engine.get_singleton and called by name, so this
## script still compiles on a build that ships without the extension (Web).
##
## Achievements, Steam Cloud saves and rich presence wait for a real app ID.

## Set once the Steam Direct app exists. 0 means a release build does not start Steam.
const RELEASE_APP_ID := 0
## Valve's test app (Spacewar), used by debug and editor builds.
const DEV_APP_ID := 480
## Off for now: with the test app on, Steam shows the player as playing Spacewar.
## Turn on to test the Steam keyboard or other Steam features in debug builds.
const DEV_STEAM_ENABLED := false

const STEAM_SINGLETON := "Steam"
const INIT_RESULT_OK := 0
const FLOATING_TEXT_INPUT_SINGLE_LINE := 0

var _steam: Object = null
var _active := false


func _ready() -> void:
	_start()


func _exit_tree() -> void:
	if not _active:
		return
	_steam.call("steamShutdown")
	_active = false


func is_active() -> bool:
	return _active


## Opens Steam's floating on-screen keyboard beside the field (Big Picture or a Steam Deck).
## Steam returns false and shows nothing anywhere else, so this is safe to call on any PC.
func show_text_keyboard(field: Control) -> void:
	if not _active or field == null or not field.is_inside_tree():
		return
	var rect := _field_window_rect(field)
	_steam.call(
		"showFloatingGamepadTextInput",
		FLOATING_TEXT_INPUT_SINGLE_LINE,
		int(rect.position.x),
		int(rect.position.y),
		int(rect.size.x),
		int(rect.size.y)
	)


func _start() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var app_id := _app_id()
	if app_id == 0:
		return
	if not Engine.has_singleton(STEAM_SINGLETON):
		return
	_steam = Engine.get_singleton(STEAM_SINGLETON)
	# embed_callbacks: GodotSteam runs Steam's callbacks every frame itself.
	var result: Variant = _steam.call("steamInitEx", app_id, true)
	var status := -1
	var verbal := ""
	if result is Dictionary:
		var info: Dictionary = result
		status = int(info.get("status", -1))
		verbal = str(info.get("verbal", ""))
	_active = status == INIT_RESULT_OK
	if not _active:
		print("Steam not started: %s" % verbal)


func _app_id() -> int:
	if OS.is_debug_build():
		return DEV_APP_ID if DEV_STEAM_ENABLED else 0
	return RELEASE_APP_ID


## Steam wants the field in game window pixels; the UI is laid out at 1920x1080 and stretched.
func _field_window_rect(field: Control) -> Rect2:
	var to_window := field.get_viewport().get_final_transform() * field.get_global_transform_with_canvas()
	return to_window * Rect2(Vector2.ZERO, field.size)
