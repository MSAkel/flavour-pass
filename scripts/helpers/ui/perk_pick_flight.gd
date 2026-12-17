class_name PerkPickFlight
extends RefCounted

## The pick transition shared by PerkPanel (event perks) and StationPerkPick (Station level perks):
## the taken option cards leave their row, the rest of the panel fades out while they grow into the
## centre of the screen, hold there, then shrink into their target: the chef portrait for an event
## perk, the Station's badge for a Station perk. With no target on screen they shrink and fade where
## they stand. The flown cards are freed at the end; the caller puts the faded part back (modulate)
## when it next builds the panel. Durations divide by GameClock.game_speed. Numbers untuned.

const NO_TARGET := Vector2.INF

const RISE_DURATION := 0.35
const RISE_SCALE := 1.25
const HOLD_DURATION := 0.3
const FLY_DURATION := 0.45
const FLY_END_SCALE := 0.08
## Share of the flight, at its end, over which the cards fade out.
const FLY_FADE_SHARE := 0.35
## The option cards scale up from nothing as the panel opens.
const APPEAR_DURATION := 0.1


## Scales freshly built option cards up from their centre. Waits a frame so the container has sized
## them (the pivot needs their size); they stay hidden at scale 0 until then.
static func appear(options: Array[Control]) -> void:
	if options.is_empty():
		return
	for option: Control in options:
		option.scale = Vector2.ZERO
	await options[0].get_tree().process_frame
	var speed := maxf(GameClock.game_speed, 0.01)
	for option: Control in options:
		if not is_instance_valid(option) or option.get_parent() == null:
			continue
		option.pivot_offset = option.size * 0.5
		option.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT) \
			.tween_property(option, "scale", Vector2.ONE, APPEAR_DURATION / speed)


## options: the taken option cards (children of a container inside rest). host: a plain Control
## that covers the screen (the panel's root), the cards fly as its children. rest: what fades out.
## target: where the cards land, in viewport coordinates, or NO_TARGET.
static func play(options: Array[Control], host: Control, rest: CanvasItem, target: Vector2) -> void:
	if options.is_empty():
		return
	host.get_viewport().gui_release_focus()
	var speed := maxf(GameClock.game_speed, 0.01)
	var to_host := host.get_global_transform_with_canvas().affine_inverse()
	var screen_centre := to_host * (host.get_viewport_rect().size * 0.5)
	var group_centre := Vector2.ZERO
	for option: Control in options:
		option.reparent(host, true)
		option.pivot_offset = option.size * 0.5
		option.propagate_call("set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])
		group_centre += option.position + option.pivot_offset
	group_centre /= options.size()

	var rise := host.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(rest, "modulate:a", 0.0, RISE_DURATION * 0.8 / speed)
	for option: Control in options:
		var offset := option.position + option.pivot_offset - group_centre
		var centre := screen_centre + offset * RISE_SCALE
		rise.tween_property(option, "position", centre - option.pivot_offset, RISE_DURATION / speed)
		rise.tween_property(option, "scale", Vector2.ONE * RISE_SCALE, RISE_DURATION / speed)
	await rise.finished
	if not is_instance_valid(host):
		return
	await host.get_tree().create_timer(HOLD_DURATION / speed).timeout
	if not is_instance_valid(host):
		return

	var fly_duration := FLY_DURATION / speed
	var fly := host.create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for option: Control in options:
		if not is_instance_valid(option):
			continue
		var end := option.position + option.pivot_offset if target == NO_TARGET else to_host * target
		fly.tween_property(option, "position", end - option.pivot_offset, fly_duration)
		fly.tween_property(option, "scale", Vector2.ONE * FLY_END_SCALE, fly_duration)
		fly.tween_property(option, "modulate:a", 0.0, fly_duration * FLY_FADE_SHARE) \
			.set_delay(fly_duration * (1.0 - FLY_FADE_SHARE))
	await fly.finished
	for option: Control in options:
		if is_instance_valid(option):
			option.queue_free()


## Centre of the chef portrait in viewport coordinates, or NO_TARGET when it is not on screen.
static func chef_portrait_target(tree: SceneTree) -> Vector2:
	var panel := tree.get_first_node_in_group("card_sell_panel") as CardSellPanel
	if panel == null or not panel.is_visible_in_tree():
		return NO_TARGET
	return panel.get_canvas_transform() * panel.get_portrait_rect().get_center()


## Centre of the badge of the first Station of this type, in viewport coordinates, or NO_TARGET.
static func station_badge_target(type_id: String) -> Vector2:
	var board := StationManager.get_board()
	if board == null:
		return NO_TARGET
	for i in StationManager.get_station_count():
		if StationManager.get_station_type_id(i) != type_id:
			continue
		var rect := board.get_station_badge_screen_rect(i)
		return NO_TARGET if rect.size == Vector2.ZERO else rect.get_center()
	return NO_TARGET
