class_name UiPunch
extends AnimationPlayer

## A quick scale pop on its parent Control: instance ui_punch.tscn as a child of what should pop.
## punch peaks at 1.12, punch_big at 1.4 (ui_punch_animations.tres), both on the parent's offset
## transform, so the parent needs offset_transform_enabled; a container's re-sort leaves it alone.
## Scaled by the game speed. Numbers untuned.


## Pops the parent; a running pop starts over.
func punch(big: bool = false) -> void:
	speed_scale = GameClock.game_speed
	stop(true)
	play(&"punch_big" if big else &"punch")
	advance(0.0)


## Stops a pop and puts the parent back to size.
func settle() -> void:
	stop(true)
	var target := get_parent() as Control
	if target != null:
		target.offset_transform_scale = Vector2.ONE
