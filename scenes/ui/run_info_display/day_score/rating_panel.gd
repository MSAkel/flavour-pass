class_name RatingPanel
extends PanelContainer

## The Turn's rating, top right above the Day target bar.
## Idle it shows the star and "Rating 0", or "- x N" when Meals on another Station left +Mult
## waiting for the Station that cooks next (Next Station Meals, Plan B). While a Turn resolves it shows Flavour x Mult, counting
## up as cards trigger. Once every trigger is done the pair merges into the Turn total, which then
## counts down to 0 while the target bar fills. Look lives in rating_panel.tscn.

enum Product { NONE = -1, FLAVOUR = 0, MULT = 1 }

const GROUP := "rating_panel"

## Longest wait for score floats still popping when the merge is requested.
const IN_FLIGHT_WAIT_CAP := 1.2

## A Flavour or Mult gain flashes its number this bright, then settles. Numbers never scale,
## so they stay inside the panel's border.
const GAIN_FLASH := Color(1.5, 1.5, 1.5, 1.0)
const GAIN_FLASH_DURATION := 0.25
## A landing also kicks the number: it tilts to one side (alternating per landing) and bumps up,
## then springs back. The angle grows with the Turn's trigger streak (ScoreStreak.heat), from
## KICK_ANGLE_MIN to KICK_ANGLE_MAX degrees. All untuned.
const KICK_ANGLE_MIN := 4.0
const KICK_ANGLE_MAX := 9.0
## How far the number bumps up, in pixels.
const KICK_LIFT := 3.5
## Time to reach the kick pose, then time to spring back to straight.
const KICK_HIT := 0.04
const KICK_DURATION := 0.18
## ValueArea clips its contents. A wide number tilts less, so its corners never rise or drop
## more than this many pixels.
const KICK_CORNER_ROOM := 4.0
## An xMult float lands harder: a bigger kick, a flash in the xMult colour (a modulate over the
## purple number, which reads hot red-orange) and a small camera shake. All untuned.
const XMULT_KICK_ANGLE := 12.0
const XMULT_FLASH := Color(1.9, 0.7, 0.3, 1.0)
const XMULT_FLASH_DURATION := 0.3
const XMULT_SHAKE_STRENGTH := 5.0
const XMULT_SHAKE_DURATION := 0.15
## Smallest font a number shrinks to when it would not fit the panel.
const MIN_FONT_SIZE := UiText.MIN_SIZE

const MERGE_DURATION := 0.20
const TOTAL_FLASH_DURATION := 0.35
## Hold on the merged total before the Turn moves on to commit it.
const TOTAL_HOLD := 0.15
## Pause on the total before it drains into the target bar.
const DRAIN_DELAY := 0.35
const DRAIN_DURATION := 0.8

## Share of the Day target a Turn must add for the star to brighten and the bar to glow,
## and for the star to also throw particles. Untuned.
const BRIGHT_FRACTION := 0.2
const PARTICLE_FRACTION := 0.3
const STAR_BRIGHT_MODULATE := Color(1.6, 1.45, 1.1, 1.0)

## The Turn that reaches the Day's goal: the total catches fire (GoalFlames behind it, a warm
## pulse on the number) for GOAL_HEAT_LEAD before it drains, and the bar holds at the goal (see
## DayTargetBar). A Turn worth GOAL_BIG_RATIO times what was still needed, or more, burns up to
## GOAL_FLAME_AMOUNT_MAX particles at up to GOAL_FLAME_SPEED_MAX times their scene speed. Untuned.
const GOAL_HEAT_LEAD := 0.3
const GOAL_PULSE_HOT := Color(1.6, 1.15, 0.7, 1.0)
const GOAL_PULSE_COOL := Color(1.2, 0.95, 0.75, 1.0)
const GOAL_PULSE_PERIOD := 0.32
const GOAL_BIG_RATIO := 2.0
const GOAL_FLAME_AMOUNT_MAX := 90
const GOAL_FLAME_SPEED_MAX := 1.6

const CAMERA_SHAKE_MIN := 3.0
const CAMERA_SHAKE_MAX := 14.0
const SHAKE_DURATION := 0.36

## Bar the Turn total drains into.
@export var target_bar: DayTargetBar

@onready var caption_label: Label = %CaptionLabel
@onready var star: TextureRect = %Star
@onready var star_particles: CPUParticles2D = %StarParticles
@onready var goal_flames: CPUParticles2D = %GoalFlames
@onready var value_area: Control = %ValueArea
@onready var value_label: Label = %ValueLabel
@onready var formula: HBoxContainer = %Formula
@onready var flavour_label: Label = %FlavourLabel
@onready var times_label: Label = %TimesLabel
@onready var mult_label: Label = %MultLabel

var _accepting := false
## Latest Hour values from the tile map. Floats reserve these as they spawn.
var _target_flavour := 0
var _target_mult := 1
## Per product: ticket -> value that ticket shows when its float lands.
var _pending: Array[Dictionary] = [{}, {}]
var _last_applied_ticket: Array[int] = [-1, -1]
## Tickets reserved by xMult floats (ticket -> true). They land with the heavy hit.
var _xmult_tickets: Dictionary = {}
var _next_ticket := 0
var _shown_values: Array[int] = [0, 1]

var _flavour_counter: CountingNumber
var _mult_counter: CountingNumber
var _total_counter: CountingNumber
var _fx_tweens: Dictionary = {}
## Kick tweens per label, apart from the brightness tweens so the two never fight.
var _kick_tweens: Dictionary = {}
## Current kick lift and tilt (radians) per label, and the label's y as the Formula row last
## sorted it. A sort resets both position and rotation, so they are put back after each one.
var _kick_lift: Dictionary = {}
var _kick_angle: Dictionary = {}
var _kick_base_y: Dictionary = {}
## Flips each landing, so kicks alternate sides.
var _kick_side := 1.0
var _star_tween: Tween
## Font size each number has in the scene, before any shrink to fit.
var _base_font_sizes: Dictionary = {}
## GoalFlames amount and speeds as set in the scene; a bigger goal-clearing Turn scales them up.
var _flame_base_amount := 0
var _flame_base_velocity := Vector2.ZERO


## The panel currently taking score floats, or null outside a presented resolve.
static func find_accepting(tree: SceneTree) -> RatingPanel:
	if tree == null:
		return null
	var panel := tree.get_first_node_in_group(GROUP) as RatingPanel
	if panel == null or not panel.is_accepting():
		return null
	return panel


## Which number a floating text payout feeds, read from its stat icon.
static func product_for_float(icon: Texture2D, target_icon: Texture2D) -> Product:
	if icon == null or target_icon != null:
		return Product.NONE
	if icon == TileCard.ICON_FLAVOUR:
		return Product.FLAVOUR
	if icon == TileCard.ICON_MULT:
		return Product.MULT
	return Product.NONE


func _ready() -> void:
	add_to_group(GROUP)
	clip_contents = false
	caption_label.text = GameTerms.RATING.to_upper()
	for label: Label in [flavour_label, times_label, mult_label, value_label]:
		# Sizes at 100%; the fit scales them by Text size.
		_base_font_sizes[label] = UiText.base_size(label, &"font_size")
	value_area.resized.connect(_fit_text)
	EventBus.text_scale_changed.connect(func(_scale: float) -> void: _fit_text())
	_flame_base_amount = goal_flames.amount
	_flame_base_velocity = Vector2(goal_flames.initial_velocity_min, goal_flames.initial_velocity_max)
	# Count-ups re-sort the Formula row every frame, which resets each label's y and rotation: put
	# the kick pose back on top once it has sorted.
	formula.sort_children.connect(_reapply_kick_pose)

	_flavour_counter = CountingNumber.new(
		self,
		func(_text: String) -> void: pass,
		false,
		func(as_int: int) -> void: _set_text(flavour_label, _format_flavour(as_int))
	)
	_mult_counter = CountingNumber.new(
		self,
		func(_text: String) -> void: pass,
		false,
		func(as_int: int) -> void: _set_text(mult_label, CountingNumber.format_int(maxi(1, as_int)))
	)
	_total_counter = CountingNumber.new(
		self,
		func(_text: String) -> void: pass,
		false,
		func(as_int: int) -> void: _set_text(value_label, CountingNumber.format_int(as_int))
	)

	EventBus.turn_ended.connect(_on_turn_ended)
	EventBus.hour_results_reset.connect(_on_hour_results_reset)
	EventBus.hour_results_changed.connect(_on_hour_results_changed)
	EventBus.hour_score_presentation_requested.connect(_on_hour_score_presentation_requested)
	EventBus.round_score_commit_animation_requested.connect(_on_round_score_commit_animation_requested)
	EventBus.run_state_loaded.connect(_show_idle)
	EventBus.next_station_gifts_changed.connect(_refresh_waiting)
	EventBus.turn_started.connect(_refresh_waiting)
	EventBus.card_played.connect(_on_card_played)

	_show_idle()


func is_accepting() -> bool:
	return _accepting


## Reserves the current Hour value for a float that will land later. [param multiplicative]
## marks an xMult float, which lands with a heavier hit.
func reserve(product: int, multiplicative: bool = false) -> int:
	var ticket := _next_ticket
	_next_ticket += 1
	_pending[product][ticket] = _target_value(product)
	if multiplicative:
		_xmult_tickets[ticket] = true
	return ticket


## A float landed. Shows the value it reserved unless a later float already landed.
func absorb(product: int, ticket: int) -> void:
	if not _pending[product].has(ticket):
		return
	var value: int = _pending[product][ticket]
	_pending[product].erase(ticket)
	var heavy := _xmult_tickets.has(ticket)
	_xmult_tickets.erase(ticket)
	if not _accepting or ticket < _last_applied_ticket[product]:
		return
	_last_applied_ticket[product] = ticket
	_show_value(product, value, heavy)


## Float was freed before landing.
func cancel(product: int, ticket: int) -> void:
	if product == Product.FLAVOUR or product == Product.MULT:
		_pending[product].erase(ticket)
	_xmult_tickets.erase(ticket)


func _target_value(product: int) -> int:
	return _target_flavour if product == Product.FLAVOUR else _target_mult


func _has_floats_in_flight() -> bool:
	return not _pending[Product.FLAVOUR].is_empty() or not _pending[Product.MULT].is_empty()


#region States

## Star and "Rating 0".
func _show_idle() -> void:
	_accepting = false
	_douse()
	_kill_fx()
	_clear_pending()
	_total_counter.snap_to(0)
	formula.visible = false
	_reset_control(value_label)
	value_label.visible = true
	_reset_star()
	_refresh_waiting()


## Flavour x Mult from "-" x 1.
func _show_formula() -> void:
	_kill_fx()
	_clear_pending()
	_shown_values = [0, 1]
	var waiting := _waiting_mult()
	_shown_values = [0, waiting]
	_flavour_counter.snap_to(0)
	_mult_counter.snap_to(waiting)
	for control: Control in [formula, flavour_label, times_label, mult_label]:
		_reset_control(control)
	formula.visible = true
	formula.queue_sort()
	value_label.visible = false


func _clear_pending() -> void:
	for ticket_values: Dictionary in _pending:
		ticket_values.clear()
	_xmult_tickets.clear()
	_last_applied_ticket = [-1, -1]


func _reset_control(control: Control) -> void:
	control.scale = Vector2.ONE
	control.modulate = Color.WHITE
	_straighten(control)


## Drops any kick pose: no tilt, and back to the y the Formula row sorted it to.
func _straighten(control: Control) -> void:
	control.rotation = 0.0
	if _kick_lift.has(control):
		control.position.y = float(_kick_base_y.get(control, control.position.y))
		_kick_lift.erase(control)
		_kick_base_y.erase(control)
	_kick_angle.erase(control)


func _reset_star() -> void:
	if _star_tween != null and _star_tween.is_valid():
		_star_tween.kill()
	star.modulate = Color.WHITE

#endregion


#region Hour lifecycle

func _on_turn_ended() -> void:
	if PlaytestContext.skip_presentation:
		return
	_show_formula()
	_accepting = true


func _on_hour_results_reset() -> void:
	_target_flavour = 0
	_target_mult = 1
	if _accepting:
		_show_formula()


func _on_hour_results_changed(_segment_index: int, flavour: int, mult: float, _gold: int) -> void:
	_target_flavour = flavour
	_target_mult = CountingNumber.combined_display_mult(mult, 1.0)

#endregion


#region Per-trigger gains

## [param heavy] is an xMult landing: it hits even when the rounded Mult did not change.
func _show_value(product: int, value: int, heavy: bool = false) -> void:
	var previous := _shown_values[product]
	if value == previous and not heavy:
		return
	_shown_values[product] = value
	var counter := _flavour_counter if product == Product.FLAVOUR else _mult_counter
	var label := flavour_label if product == Product.FLAVOUR else mult_label
	if value != previous:
		counter.play(value)
	if heavy:
		_flash(label, XMULT_FLASH_DURATION, XMULT_FLASH)
		_kick(label, XMULT_KICK_ANGLE)
		_shake_camera(XMULT_SHAKE_STRENGTH, XMULT_SHAKE_DURATION)
		return
	_flash(label, GAIN_FLASH_DURATION)
	_kick(label)


## Brightens the number and lets it settle back. No scale, so it never leaves the border.
func _flash(label: Label, duration: float, flash: Color = GAIN_FLASH) -> Tween:
	label.modulate = flash
	var tween := _replace_fx_tween(label)
	tween.tween_property(label, "modulate", Color.WHITE, duration / GameClock.game_speed)
	return tween


## Tilts the number to one side and bumps it up, then springs it back to straight. Rotation does
## not change layout size, and the angle is capped by the number's width so ValueArea never
## clips it.
## [param angle_override] above 0 replaces the streak angle (the xMult hit).
func _kick(label: Label, angle_override: float = -1.0) -> void:
	_kick_side = -_kick_side
	var angle := lerpf(KICK_ANGLE_MIN, KICK_ANGLE_MAX, ScoreStreak.heat())
	if angle_override > 0.0:
		angle = angle_override
	var half_width := _text_width(label, label.get_theme_font_size("font_size")) * 0.5
	if half_width > KICK_CORNER_ROOM:
		angle = minf(angle, rad_to_deg(asin(KICK_CORNER_ROOM / half_width)))
	var speed := GameClock.game_speed
	if not _kick_lift.has(label):
		_kick_base_y[label] = label.position.y
	label.pivot_offset = label.size * 0.5

	var existing: Variant = _kick_tweens.get(label)
	if existing is Tween and (existing as Tween).is_valid():
		(existing as Tween).kill()
	var tween := create_tween()
	_kick_tweens[label] = tween
	tween.set_parallel(true)
	tween.tween_method(
		func(radians: float) -> void: _set_kick_angle(label, radians),
		float(_kick_angle.get(label, 0.0)), deg_to_rad(angle * _kick_side), KICK_HIT / speed
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(
		func(lift: float) -> void: _set_kick_lift(label, lift),
		float(_kick_lift.get(label, 0.0)), KICK_LIFT, KICK_HIT / speed
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.set_parallel(false)
	tween.tween_method(
		func(radians: float) -> void: _set_kick_angle(label, radians),
		deg_to_rad(angle * _kick_side), 0.0, KICK_DURATION / speed
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_method(
		func(lift: float) -> void: _set_kick_lift(label, lift),
		KICK_LIFT, 0.0, KICK_DURATION / speed
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_kick_angle(label: Label, radians: float) -> void:
	_kick_angle[label] = radians
	label.rotation = radians


func _set_kick_lift(label: Label, lift: float) -> void:
	_kick_lift[label] = lift
	label.position.y = float(_kick_base_y.get(label, label.position.y)) - lift


func _reapply_kick_pose() -> void:
	for label: Variant in _kick_lift.keys():
		var control := label as Control
		if control == null:
			continue
		_kick_base_y[control] = control.position.y
		control.position.y -= float(_kick_lift[control])
	for label: Variant in _kick_angle.keys():
		var control := label as Control
		if control != null:
			control.pivot_offset = control.size * 0.5
			control.rotation = float(_kick_angle[control])


#endregion


#region Merge into the Turn total

func _on_hour_score_presentation_requested(flavour: int, mult: float, score: int) -> void:
	_present_score(flavour, CountingNumber.combined_display_mult(mult, 1.0), score)


func _present_score(flavour: int, mult: int, score: int) -> void:
	if not formula.visible:
		_show_formula()
	await _wait_for_floats_in_flight()
	_accepting = false

	# Catch payouts that changed the Hour without a float of their own.
	_show_value(Product.FLAVOUR, flavour)
	_show_value(Product.MULT, mult)

	if score <= 0 or flavour <= 0:
		await _hold(TOTAL_HOLD)
		_show_idle()
		EventBus.hour_score_presentation_finished.emit()
		return

	await _hold(0.18)
	await _play_merge()
	await _play_total_pop(score)
	await _hold(TOTAL_HOLD)
	EventBus.hour_score_presentation_finished.emit()


func _wait_for_floats_in_flight() -> void:
	var timer := GameClock.create_pauseable_timer(IN_FLIGHT_WAIT_CAP / GameClock.game_speed)
	while _has_floats_in_flight() and timer.time_left > 0.0 and is_inside_tree():
		await get_tree().process_frame


func _hold(seconds: float) -> void:
	await GameClock.create_pauseable_timer(seconds / GameClock.game_speed).timeout


## Flavour and Mult slide into the x and fade, inside the panel.
func _play_merge() -> void:
	_kill_fx()
	# Settle the counts and let the row sort once, so no text change re-sorts it mid-merge.
	_flavour_counter.snap_to(_shown_values[Product.FLAVOUR])
	_mult_counter.snap_to(_shown_values[Product.MULT])
	for control: Control in [flavour_label, times_label, mult_label]:
		_reset_control(control)
	formula.queue_sort()
	await get_tree().process_frame
	var speed := GameClock.game_speed

	var center_x := times_label.position.x + times_label.size.x * 0.5
	var merge := create_tween()
	merge.set_parallel(true)
	for control: Control in [flavour_label, mult_label]:
		var target_x := center_x - control.size.x * 0.5
		merge.tween_property(control, "position:x", target_x, MERGE_DURATION / speed).set_trans(
			Tween.TRANS_BACK
		).set_ease(Tween.EASE_IN)
		merge.tween_property(control, "modulate", Color(1.0, 1.0, 1.0, 0.0), MERGE_DURATION / speed).set_ease(
			Tween.EASE_IN
		)
	merge.tween_property(times_label, "modulate", Color(1.0, 1.0, 1.0, 0.0), MERGE_DURATION / speed)
	await TweenWait.finished(self, merge)
	formula.visible = false


## The total flashes in and counts up.
func _play_total_pop(score: int) -> void:
	var intensity := ScoreReadoutStyle.intensity_for_score(score)
	_total_counter.snap_to(0)
	value_label.visible = true
	_reset_control(value_label)

	AudioManager.play_sfx(UISounds.STATION_RESULT)
	_shake_screen(intensity)
	var count_tween := _total_counter.play(score)
	var flash := _flash(value_label, TOTAL_FLASH_DURATION)
	await TweenWait.finished(self, count_tween)
	await TweenWait.finished(self, flash)

#endregion


#region Drain into the target bar

func _on_round_score_commit_animation_requested(transfer_amount: int, round_score_before: int) -> void:
	if not GameManager.is_processing_turn:
		return
	_drain_into_bar(transfer_amount, round_score_before)


func _drain_into_bar(amount: int, before: int) -> void:
	var after := before + amount
	if amount <= 0 or target_bar == null:
		_show_idle()
		EventBus.round_score_count_finished.emit()
		return

	# Decided once, before anything moves: this Turn reaches the Day's goal.
	var required := GameManager.required_score
	var clears := required > 0 and before < required and required <= after
	if clears:
		_ignite(float(amount) / float(maxi(required - before, 1)))
		await _hold(GOAL_HEAT_LEAD)

	await _hold(DRAIN_DELAY)
	var speed := GameClock.game_speed
	var duration := DRAIN_DURATION / speed
	var fraction := float(amount) / float(maxi(required, 1))
	var bright := fraction >= BRIGHT_FRACTION or clears
	if bright:
		_brighten_star(fraction >= PARTICLE_FRACTION or clears)

	_total_counter.kill()
	if clears:
		# The bar drives the count, so the number holds with the bar at the goal.
		await target_bar.play_fill(
			before, after, duration, bright, fraction, true,
			func(shown: int) -> void: _set_text(value_label, CountingNumber.format_int(maxi(after - shown, 0)))
		)
		_douse()
	else:
		var drain := create_tween()
		drain.tween_method(
			func(value: float) -> void: _set_text(value_label, CountingNumber.format_int(int(round(value)))),
			float(amount),
			0.0,
			duration
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		await target_bar.play_fill(before, after, duration, bright, fraction)
		await TweenWait.finished(self, drain)
	_settle_star()
	_show_idle_keeping_star()
	EventBus.round_score_count_finished.emit()


func _brighten_star(with_particles: bool) -> void:
	_reset_star()
	_star_tween = create_tween()
	_star_tween.tween_property(star, "modulate", STAR_BRIGHT_MODULATE, 0.18 / GameClock.game_speed)
	if with_particles:
		star_particles.position = star.size * 0.5
		star_particles.restart()


func _settle_star() -> void:
	if _star_tween != null and _star_tween.is_valid():
		_star_tween.kill()
	_star_tween = create_tween()
	_star_tween.tween_property(star, "modulate", Color.WHITE, 0.3 / GameClock.game_speed)


## The total catches fire: flames behind the number and a warm pulse on it, bigger the more the
## Turn was worth against what the goal still needed ([param ratio] is at least 1).
func _ignite(ratio: float) -> void:
	var strength := clampf((ratio - 1.0) / (GOAL_BIG_RATIO - 1.0), 0.0, 1.0)
	var amount := int(lerpf(float(_flame_base_amount), float(GOAL_FLAME_AMOUNT_MAX), strength))
	if goal_flames.amount != amount:
		goal_flames.amount = amount
	var speed_scale := lerpf(1.0, GOAL_FLAME_SPEED_MAX, strength)
	goal_flames.initial_velocity_min = _flame_base_velocity.x * speed_scale
	goal_flames.initial_velocity_max = _flame_base_velocity.y * speed_scale
	# The total is right-aligned: burn under the digits, across their width.
	var text_width := _text_width(value_label, value_label.get_theme_font_size("font_size"))
	var under_digits := Vector2(value_label.size.x - text_width * 0.5, value_label.size.y * 0.75)
	goal_flames.global_position = value_label.get_global_transform() * under_digits
	goal_flames.emission_rect_extents = Vector2(maxf(text_width * 0.5, 8.0), goal_flames.emission_rect_extents.y)
	goal_flames.emitting = true

	var half := GOAL_PULSE_PERIOD * 0.5 / GameClock.game_speed
	value_label.modulate = GOAL_PULSE_HOT
	var pulse := _replace_fx_tween(value_label)
	pulse.set_loops()
	pulse.tween_property(value_label, "modulate", GOAL_PULSE_COOL, half).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(value_label, "modulate", GOAL_PULSE_HOT, half).set_trans(Tween.TRANS_SINE)


## Stops new flames; the ones in the air burn out.
func _douse() -> void:
	goal_flames.emitting = false


## Back to "Rating 0" while the star eases back on its own.
func _show_idle_keeping_star() -> void:
	_accepting = false
	_douse()
	_kill_fx()
	_clear_pending()
	_total_counter.snap_to(0)
	formula.visible = false
	_reset_control(value_label)
	value_label.visible = true
	_refresh_waiting()

#endregion


#region Waiting Mult

## Mult the Station that cooks next starts its Turn with: 1 plus +Mult other Stations left for it.
func _waiting_mult() -> int:
	var map := get_tree().get_first_node_in_group("board_group") as Board if is_inside_tree() else null
	if map == null or not map.is_node_ready():
		return 1
	return CountingNumber.combined_display_mult(
		1.0 + MealRules.waiting_station_mult(map, map.get_cooking_segment()), 1.0
	)


## While idle, "- x N" when Mult is waiting, else "Rating 0".
func _refresh_waiting() -> void:
	if _accepting:
		return
	var waiting := _waiting_mult()
	var show_waiting := waiting > 1
	formula.visible = show_waiting
	value_label.visible = not show_waiting
	if show_waiting:
		_shown_values = [0, waiting]
		_flavour_counter.snap_to(0)
		_mult_counter.snap_to(waiting)
		formula.queue_sort()


func _on_card_played(_card_ui: CardUI) -> void:
	_refresh_waiting()

#endregion


#region Helpers

func _replace_fx_tween(control: Control) -> Tween:
	var existing: Variant = _fx_tweens.get(control)
	if existing is Tween and (existing as Tween).is_valid():
		(existing as Tween).kill()
	var tween := create_tween()
	_fx_tweens[control] = tween
	return tween


func _kill_fx() -> void:
	for tweens: Dictionary in [_fx_tweens, _kick_tweens]:
		for tween: Variant in tweens.values():
			if tween is Tween and (tween as Tween).is_valid():
				(tween as Tween).kill()
	for control: Variant in _kick_tweens.keys():
		if control is Control:
			_straighten(control as Control)
	_fx_tweens.clear()
	_kick_tweens.clear()


func _set_text(label: Label, text: String) -> void:
	if label.text == text:
		return
	label.text = text
	_fit_text()


## Shrinks the numbers just enough to fit inside the panel's border, and back to their scene
## size once they fit again.
func _fit_text() -> void:
	var available := value_area.size.x
	if available <= 0.0:
		return
	_fit_labels([value_label], available, 0.0)
	_fit_labels(
		[flavour_label, times_label, mult_label],
		available,
		float(formula.get_theme_constant("separation") * 2)
	)


func _fit_labels(labels: Array[Label], available: float, gaps: float) -> void:
	var widths := 0.0
	for label: Label in labels:
		widths += _text_width(label, UiText.size(int(_base_font_sizes[label])))
	var factor := 1.0 if widths + gaps <= available else maxf(available - gaps, 1.0) / widths
	for label: Label in labels:
		var font_size := maxi(MIN_FONT_SIZE, floori(UiText.size(int(_base_font_sizes[label])) * factor))
		if label.get_theme_font_size("font_size") != font_size:
			label.add_theme_font_size_override("font_size", font_size)


func _text_width(label: Label, font_size: int) -> float:
	var font := label.get_theme_font("font")
	var outline := label.get_theme_constant("outline_size")
	return font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + outline


func _format_flavour(value: int) -> String:
	return "-" if value == 0 else CountingNumber.format_int(value)


func _shake_screen(intensity: float) -> void:
	_shake_camera(lerpf(CAMERA_SHAKE_MIN, CAMERA_SHAKE_MAX, intensity), SHAKE_DURATION)


func _shake_camera(strength: float, duration: float) -> void:
	var camera := get_viewport().get_camera_2d() as ShakeCamera
	if camera == null:
		return
	camera.shake(strength, duration)


func _exit_tree() -> void:
	for counter: CountingNumber in [_flavour_counter, _mult_counter, _total_counter]:
		if counter != null:
			counter.kill()

#endregion
