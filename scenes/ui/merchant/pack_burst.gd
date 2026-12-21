class_name PackBurst
extends Node2D

## The burst when a bought pack opens: an oval spray of glowing dots and two rings. The look and
## timing live in pack_burst.tscn (the burst animation); play it there to preview. It plays once
## when added and frees itself when done. Not scaled by game speed, like the rest of the opening.

@onready var _player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	_player.animation_finished.connect(func(_name: StringName) -> void: queue_free())
	_player.play(&"burst")
