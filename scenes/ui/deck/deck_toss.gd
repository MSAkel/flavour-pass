class_name DeckToss
extends Control

## A bought card tossed into the draw pile: it flies up and a little right, then falls onto the pile
## faster and faster, tilting, turning onto its side (x squashed) and shrinking, with light trails
## streaming from under it. The look (trail colours, widths, blend) and the flight (the toss
## animation in deck_toss_animations.tres: drift, arc, tilt, turn, shrink, fades) live in the scene.
## Only the start, the peak and the landing change per toss: they are set on a copy of the animation.
## Play it with DeckToss.toss(card, from_rect, host); it frees itself when done.

## Loaded on use: the scene carries this script, so a preload would be circular.
const SCENE_PATH := "res://scenes/ui/deck/deck_toss.tscn"
const CARD_UI_SCENE := preload("uid://dt0t3awb0mejg")
const TOSS := &"toss"
## Library the per-toss copy of the animation is played from.
const RUNTIME_LIBRARY := &"run"

## How far above its start the card peaks, in px.
const RISE := 250.0
## Card height on landing as a share of the pile's.
const END_SIZE := 0.5
## Trail samples kept: more means longer lines.
const TRAIL_POINTS := 6
## Each trail's spread from the card's centre line, as a share of the card's current width.
const TRAIL_SPREAD: Array[float] = [-0.3, 0.0, 0.3]

@onready var _trails: Node2D = %Trails
@onready var _card_holder: Control = %CardHolder
@onready var _turn: Control = %Turn
@onready var _player: AnimationPlayer = %AnimationPlayer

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
	set_process(false)
	var to_local := get_global_transform().affine_inverse()
	var pile_rect := hud.get_pile_rect()
	var start := to_local * from_rect.get_center()
	var end := to_local * pile_rect.get_center()
	var end_scale := pile_rect.size.y * END_SIZE / maxf(from_rect.size.y, 1.0)

	_card_holder.size = from_rect.size
	var face: CardUI = CARD_UI_SCENE.instantiate()
	face.configure_interaction(CardUI.InteractionMode.PREVIEW)
	_turn.add_child(face)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.size = from_rect.size
	face.set_card(card)
	_trail_width = from_rect.size.x

	# The arc is a parabola whose top is RISE above the start (and above the pile). Its two halves
	# are the animation's ease-out and ease-in keys; only the peak's height and time change here.
	var dy := end.y - start.y
	var h := maxf(RISE, -dy + RISE * 0.5)
	var a := -2.0 * h - 2.0 * sqrt(h * h + h * dy)
	var b := dy - a
	var peak_share := clampf(-a / (2.0 * b), 0.01, 0.99)

	var flight := _player.get_animation(TOSS).duplicate() as Animation
	var half := from_rect.size * 0.5
	_set_keys(flight, "CardHolder:position:x", [start.x - half.x, end.x - half.x])
	_set_keys(flight, "CardHolder:position:y", [start.y - half.y, start.y - h - half.y, end.y - half.y])
	flight.track_set_key_time(flight.find_track(^"CardHolder:position:y", Animation.TYPE_VALUE), 1, flight.length * peak_share)
	_set_keys(flight, "CardHolder:scale", [Vector2.ONE, Vector2.ONE * end_scale])
	var library := AnimationLibrary.new()
	library.add_animation(TOSS, flight)
	_player.add_animation_library(RUNTIME_LIBRARY, library)

	_player.animation_finished.connect(func(_name: StringName) -> void: _land(hud))
	_player.speed_scale = GameClock.game_speed
	_player.play(StringName("%s/%s" % [RUNTIME_LIBRARY, TOSS]))
	_player.advance(0.0)
	_record_trail()
	set_process(true)


static func _set_keys(animation: Animation, path: String, values: Array) -> void:
	var track := animation.find_track(NodePath(path), Animation.TYPE_VALUE)
	for i in values.size():
		animation.track_set_key_value(track, i, values[i])


## Runs after the AnimationPlayer (process_priority in the scene), so it sees this frame's pose.
func _process(_delta: float) -> void:
	_record_trail()


## Adds the card's centre to the trail and redraws every line behind it.
func _record_trail() -> void:
	var center := _card_holder.position + _card_holder.size * 0.5
	var width_scale := _card_holder.scale.y * _turn.scale.x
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
	_redraw_trails()


func _redraw_trails() -> void:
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


func _land(hud: DeckHud) -> void:
	if is_instance_valid(hud):
		hud.pulse()
	queue_free()
