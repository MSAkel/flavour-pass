extends Node

## Game speed and the pausable timer. Presentation durations divide by game_speed.

signal game_speed_changed(new_speed: float)

var _game_speed: float = 1.0

var game_speed: float:
	get:
		return _game_speed
	set(value):
		_game_speed = GameSettings.normalize_game_speed(value)
		game_speed_changed.emit(_game_speed)


func _ready() -> void:
	GameSettings.ensure_loaded()
	game_speed = GameSettings.game_speed


## Sets the speed and stores it in the settings.
func set_game_speed(speed: float) -> void:
	game_speed = speed
	GameSettings.set_game_speed(game_speed)


## Scene timer that stops while the pause menu freezes the tree.
## SceneTree.create_timer ignores pause unless process_always is false.
func create_pauseable_timer(duration: float) -> SceneTreeTimer:
	return get_tree().create_timer(duration, false)
