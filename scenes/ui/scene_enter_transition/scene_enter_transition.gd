class_name SceneEnterTransition
extends CanvasLayer

## Holds on a randomly chosen Feast icon over black, then reveals the newly loaded scene. The icon
## pops in and drifts up (enter), then bobs while it waits (float, from the end of enter) and the
## black fades away (leave): animations in scene_enter_transition_animations.tres. Real time.

## Seconds from the start to the fade.
const HOLD_DURATION := 1.5

@onready var icon: TextureRect = $Icon
@onready var _player: AnimationPlayer = $Player
@onready var _float_player: AnimationPlayer = $FloatPlayer


func play() -> void:
	show()
	icon.texture = FeastStatIcons.LOADING_SPLASH.pick_random()
	_player.animation_finished.connect(_on_animation_finished)
	_player.play(&"enter")
	_player.advance(0.0)
	await get_tree().create_timer(HOLD_DURATION).timeout
	_player.play(&"leave")
	_player.advance(0.0)
	await AnimationWait.finished(_player, &"leave")
	_float_player.stop(true)
	queue_free()


func _on_animation_finished(animation: StringName) -> void:
	if animation == &"enter":
		_float_player.play(&"float")
