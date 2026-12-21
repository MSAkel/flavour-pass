class_name AnimationWait
extends RefCounted

## Awaits an AnimationPlayer's animation without hanging if it already finished, was stopped or
## was replaced by another one. animation_finished never fires for a stop() or a replaced play().
## To cut an animation short the way Tween.kill() does, use stop(true): plain stop() rewinds it and
## applies its first frame.
static func finished(player: AnimationPlayer, animation: StringName) -> void:
	if player == null or not player.is_inside_tree():
		return
	var tree := player.get_tree()
	while is_instance_valid(player) and player.is_inside_tree():
		if player.is_playing() and player.current_animation == animation:
			await tree.process_frame
			continue
		return
