class_name DeckToss
extends Control

## A bought card tossed into the draw pile: it flies up and a little right, then falls onto the pile
## faster and faster, tilting, turning onto its side (x squashed) and shrinking, with light trails
## streaming from under it. The look (trail colours, widths, blend) lives in deck_toss.tscn.
## Play it with DeckToss.toss(card, from_rect, host); it frees itself when done.

## Loaded on use: the scene carries this script, so a preload would be circular.
const SCENE_PATH := "res://scenes/ui/deck/deck_toss.tscn"
const CARD_UI_SCENE := preload("uid://dt0t3awb0mejg")

## Seconds the flight takes at game speed 1.
const DURATION := 0.4
## How far above its start the card peaks, in px.
const RISE := 250.0
## Sideways motion eases in by this power: little drift on the way up, most of it on the way down.
const X_EASE := 1.7
## Tilt the card ends on, in degrees (clockwise, the way it falls).
const TILT_DEG := 24.0
## Width the card keeps when it has turned onto its side (1 = flat to the screen).
const TURN_MIN := 0.28
## Card height on landing as a share of the pile's.
const END_SIZE := 0.5
## Share of the flight, at the end, the card fades out over.
const FADE_OUT := 0.1
## Trail samples kept: more means longer lines.
const TRAIL_POINTS := 6
## Share of the flight the trails take to grow in from under the card.
const TRAIL_GROW_IN := 0.18
## Each trail's spread from the card's centre line, as a share of the card's current width.
const TRAIL_SPREAD: Array[float] = [-0.3, 0.0, 0.3]

@onready var _trails: Node2D = %Trails
@onready var _card_holder: Control = %CardHolder

var _start := Vector2.ZERO
var _end := Vector2.ZERO
var _start_scale := 1.0
var _end_scale := 1.0
## Parabola y(t) = start.y + _a * t + _b * t^2, which peaks RISE above the start and ends on the pile.
var _a := 0.0
var _b := 0.0
var _history: Array[Vector2] = []
var _normals: Array[Vector2] = []
var _trail_width := 1.0


## Tosses a copy of card from from_rect (global) into the deck pile. host must sit on the same
## canvas as the pile, above it. Does nothing in bot runs or with no pile on screen.
static func toss(card: Card, from_rect: Rect2, host: Node) -> void:
	if PlaytestContext.skip_presentation or card == null or host == null or not host.is_inside_tree():
		return
	var hud := host.get_tree().get_first_node_in_group("deck_hud") as DeckHud
	if hud == null or not hud.is_visible_in_tree():
		return
	var node: DeckToss = (load(SCENE_PATH) as PackedScene).instantiate()
	host.add_child(node)
	node._begin(card, from_rect, hud)


func _begin(card: Card, from_rect: Rect2, hud: DeckHud) -> void:
	var to_local := get_global_transform().affine_inverse()
	var pile_rect := hud.get_pile_rect()
	_start = to_local * from_rect.get_center()
	_end = to_local * pile_rect.get_center()
	_start_scale = 1.0
	_end_scale = pile_rect.size.y * END_SIZE / maxf(from_rect.size.y, 1.0)

	_card_holder.size = from_rect.size
	_card_holder.pivot_offset = from_rect.size * 0.5
	var face: CardUI = CARD_UI_SCENE.instantiate()
	face.configure_interaction(CardUI.InteractionMode.PREVIEW)
	_card_holder.add_child(face)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.size = from_rect.size
	face.set_card(card)

	# Pick the parabola's start speed so its top is RISE above the start (and above the pile).
	var dy := _end.y - _start.y
	var h := maxf(RISE, -dy + RISE * 0.5)
	_a = -2.0 * h - 2.0 * sqrt(h * h + h * dy)
	_b = dy - _a

	_trail_width = from_rect.size.x
	_set_pose(0.0)
	var tween := create_tween()
	tween.tween_method(_set_pose, 0.0, 1.0, DURATION / GameClock.game_speed)
	tween.tween_callback(_land.bind(hud))


func _set_pose(t: float) -> void:
	var center := Vector2(
		lerpf(_start.x, _end.x, pow(t, X_EASE)),
		_start.y + _a * t + _b * t * t
	)
	var turn := lerpf(1.0, TURN_MIN, smoothstep(0.1, 1.0, t))
	var size_scale := lerpf(_start_scale, _end_scale, t * t)
	_card_holder.position = center - _card_holder.pivot_offset
	_card_holder.rotation = deg_to_rad(TILT_DEG) * smoothstep(0.0, 1.0, t)
	_card_holder.scale = Vector2(size_scale * turn, size_scale)
	_card_holder.modulate.a = 1.0 - smoothstep(1.0 - FADE_OUT, 1.0, t)
	# The trails fade out with the card, so no glow is left on the pile.
	var trail_alpha := smoothstep(0.0, TRAIL_GROW_IN, t) * _card_holder.modulate.a
	_record_trail(center, size_scale * turn, trail_alpha)


## Adds the card's centre to the trail and redraws every line behind it.
func _record_trail(center: Vector2, width_scale: float, grow: float) -> void:
	var normal := Vector2.UP
	if not _history.is_empty() and center.distance_squared_to(_history[-1]) > 0.01:
		normal = (center - _history[-1]).normalized().orthogonal()
	elif not _normals.is_empty():
		normal = _normals[-1]
	_history.append(center)
	_normals.append(normal * _trail_width * width_scale)
	while _history.size() > TRAIL_POINTS:
		_history.pop_front()
		_normals.pop_front()
	_redraw_trails(grow)


func _redraw_trails(grow: float) -> void:
	var lines := _trails.get_children()
	for i in lines.size():
		var line := lines[i] as Line2D
		if line == null:
			continue
		var spread: float = TRAIL_SPREAD[i % TRAIL_SPREAD.size()]
		var points := PackedVector2Array()
		for k in _history.size():
			points.append(_history[k] + _normals[k] * spread)
		line.points = points
		line.modulate.a = grow


func _land(hud: DeckHud) -> void:
	if is_instance_valid(hud):
		hud.pulse()
	queue_free()
