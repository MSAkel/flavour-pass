class_name StationLevelFlash
extends Control

## Golden flash around a Station badge on level up: a glow over the badge that fades, and two rings
## that spread outwards one after the other. The flash animation in station_level_flash.tscn holds
## all of it; play it there to preview. Frees itself when done.

@onready var _player: AnimationPlayer = %AnimationPlayer


func _ready() -> void:
	_player.animation_finished.connect(func(_name: StringName) -> void: queue_free())


## Call once the node is in the tree. speed is the game speed.
func play(speed: float) -> void:
	_player.speed_scale = speed
	_player.play(&"flash")
