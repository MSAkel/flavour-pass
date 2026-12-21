class_name DayTargetBar
extends PanelContainer

## Day target as a progress bar: the target on the left, what is still needed on the right.
## The rating panel drains each Turn's score into it with play_fill. Look lives in day_target_bar.tscn.

const LEFT_FORMAT := "%s left"
## The glow, the goal punch and their timing are animations in day_target_bar_animations.tres:
## glow_in (keyed for a 1 s fill and played at the fill's length), glow (the fade back) and
## goal_cross (punch, hold, settle; its method keys shake the camera and fire the burst).
const GLOW_IN := &"glow_in"
const GLOW_OUT := &"glow"
const GOAL_CROSS := &"goal_cross"
## Burst particles at the fill's end: at least this many, up to BURST_MAX_AMOUNT for a Turn that
## adds BURST_FULL_FRACTION of the target or more. Untuned.
const BURST_MIN_AMOUNT := 8
const BURST_MAX_AMOUNT := 48
const BURST_FULL_FRACTION := 0.6
## Crossing the Day's goal: the bar fills to the goal, then goal_cross plays: the camera shakes,
## the frame punches out and holds, then settles back while the burst fires at full strength and the
## rest of the fill plays out. The biggest shake in a Turn. Untuned.
const GOAL_SHAKE_STRENGTH := 10.0
const GOAL_SHAKE_DURATION := 0.3

@onready var _bar: ProgressBar = %Bar
@onready var _target_label: Label = %TargetLabel
@onready var _left_label: Label = %LeftLabel
@onready var _burst: CPUParticles2D = %Burst
@onready var _goal_player: AnimationPlayer = %GoalPlayer
@onready var _glow_player: AnimationPlayer = %GlowPlayer

var _shown_score := 0
var _fill_tween: Tween
## Starts the rest of the fill once goal_cross's hold ends (its _on_goal_held key).
var _after_goal_hold := Callable()
## Hears every score the bar shows during a fill (the rating panel counts its total down by it).
var _on_progress := Callable()


func _ready() -> void:
	_set_speed(GameClock.game_speed)
	GameClock.game_speed_changed.connect(_set_speed)
	_snap()
	EventBus.required_score_changed.connect(_refresh)
	EventBus.total_round_score_changed.connect(_on_total_round_score_changed)
	# This node readies before the run resets, so the first values can be last run's.
	EventBus.run_state_loaded.connect(_snap)


## Fills from from_score to to_score over duration. Glows on the way when glow is true, then
## bursts at the end, harder the bigger fraction (the Turn's share of the target) is.
## [param crosses_goal] plays the goal moment instead (see GOAL_*). [param on_progress] hears each
## score shown on the way. Await to wait for the fill and burst.
func play_fill(
	from_score: int,
	to_score: int,
	duration: float,
	glow: bool,
	fraction: float,
	crosses_goal: bool = false,
	on_progress: Callable = Callable()
) -> void:
	_kill_tweens()
	_on_progress = on_progress
	_show_score(from_score)
	if glow:
		# glow_in lasts 0.3 of a 1 s fill: play it at the fill's length (duration is already scaled).
		_glow_player.play(GLOW_IN, -1, 1.0 / maxf(duration * _glow_player.speed_scale, 0.01))
	if crosses_goal:
		await _play_goal_fill(from_score, to_score, duration)
	else:
		_fill_tween = create_tween()
		_fill_tween.tween_method(
			func(value: float) -> void: _show_score(int(round(value))),
			float(from_score),
			float(to_score),
			duration
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		await TweenWait.finished(self, _fill_tween)
		_show_score(to_score)
		if fraction > 0.0:
			_play_burst(fraction)
	_on_progress = Callable()
	if glow:
		_glow_player.play(GLOW_OUT)
		await AnimationWait.finished(_glow_player, GLOW_OUT)


## Speeds into the goal, hits it (shake, punch, hold), then settles back with a full burst while
## the rest of the Turn fills in behind.
func _play_goal_fill(from_score: int, to_score: int, duration: float) -> void:
	var goal := GameManager.required_score
	var share := clampf(float(goal - from_score) / float(maxi(to_score - from_score, 1)), 0.0, 1.0)
	_fill_tween = create_tween()
	_fill_tween.tween_method(
		func(value: float) -> void: _show_score(int(round(value))),
		float(from_score),
		float(goal),
		maxf(duration * share, 0.01)
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await TweenWait.finished(self, _fill_tween)
	_show_score(goal)

	# The rest of the Turn fills in while the frame settles (the bar is already full).
	_after_goal_hold = func() -> void:
		_fill_tween = create_tween()
		_fill_tween.tween_method(
			func(value: float) -> void: _show_score(int(round(value))),
			float(goal),
			float(to_score),
			maxf(duration * (1.0 - share), 0.01)
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_goal_player.play(GOAL_CROSS)
	await AnimationWait.finished(_goal_player, GOAL_CROSS)
	await TweenWait.finished(self, _fill_tween)
	_show_score(to_score)


## goal_cross key at the hit.
func _on_goal_hit() -> void:
	_shake_camera(GOAL_SHAKE_STRENGTH, GOAL_SHAKE_DURATION)


## goal_cross key at the end of the hold.
func _on_goal_held() -> void:
	_play_burst(BURST_FULL_FRACTION)
	if _after_goal_hold.is_valid():
		_after_goal_hold.call()
		_after_goal_hold = Callable()


func _shake_camera(strength: float, duration: float) -> void:
	var camera := get_viewport().get_camera_2d() as ShakeCamera
	if camera == null:
		return
	camera.shake(strength, duration)


func _play_burst(fraction: float) -> void:
	var strength := clampf(fraction / BURST_FULL_FRACTION, 0.0, 1.0)
	_burst.amount = int(lerpf(BURST_MIN_AMOUNT, BURST_MAX_AMOUNT, strength))
	_burst.initial_velocity_max = lerpf(120.0, 260.0, strength)
	var bar_rect := _bar.get_global_rect()
	var fill_x := bar_rect.position.x + bar_rect.size.x * clampf(float(_bar.value / _bar.max_value), 0.0, 1.0)
	_burst.global_position = Vector2(fill_x, bar_rect.get_center().y)
	_burst.restart()


func _snap() -> void:
	_kill_tweens()
	_bar.modulate = Color.WHITE
	_show_score(GameManager.total_round_score)


func _refresh() -> void:
	_show_score(_shown_score)


func _show_score(score: int) -> void:
	_shown_score = score
	var target := maxi(GameManager.required_score, 0)
	_bar.max_value = maxf(1.0, float(target))
	_bar.value = clampf(float(score), 0.0, _bar.max_value)
	_target_label.text = CountingNumber.format_int(target)
	_left_label.text = LEFT_FORMAT % CountingNumber.format_int(maxi(target - score, 0))
	if _on_progress.is_valid():
		_on_progress.call(score)


func _on_total_round_score_changed() -> void:
	# Turn resolve fills the bar when the rating panel drains into it.
	if GameManager.is_processing_turn:
		return
	_snap()


func _kill_tweens() -> void:
	if _fill_tween != null and _fill_tween.is_valid():
		_fill_tween.kill()
	_goal_player.stop(true)
	_glow_player.stop(true)
	_after_goal_hold = Callable()
	offset_transform_scale = Vector2.ONE
	_on_progress = Callable()


func _set_speed(speed: float) -> void:
	_goal_player.speed_scale = speed
	_glow_player.speed_scale = speed
