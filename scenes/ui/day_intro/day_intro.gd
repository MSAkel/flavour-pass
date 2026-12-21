extends Control

## Center-screen phase overlay: a band across the screen with the phase name in it.
## The Day intro plays two overlays in a row: "Day N", then "Prep". The HUD's day label takes the new
## day once "Day N" has gone (day_intro_landed). RoundFlow holds Prep until the whole intro finishes.
## The same overlay announces the other phases (RoundFlow: Service, Night).
##
## Each overlay is the overlay animation (day_intro_animations.tres): the band opens and the title
## follows a beat later, it holds, then the title shrinks first and the band closes. Timings untuned.

## Short beat between "Day N" and "Prep", and after the last overlay before play resumes.
const GAP_DURATION := 0.08
const OVERLAY := &"overlay"

@onready var _title: Label = %TitleLabel
@onready var _player: AnimationPlayer = %AnimationPlayer

## Bumped by every new intro, so an older sequence still awaiting stops where it is.
var _generation := 0


func _ready() -> void:
	hide()
	PadMenu.register(self, focus_default, is_gamepad_menu_active)
	EventBus.day_intro_requested.connect(_on_day_intro_requested)
	EventBus.phase_intro_requested.connect(_on_phase_intro_requested)


## InputManager menu hook. Gameplay input waits until the overlay is gone.
func is_gamepad_menu_active() -> bool:
	return visible


## InputManager menu hook. Nothing here takes focus.
func focus_default() -> void:
	pass


## "Day N" pops and goes (the HUD takes the new day), then "Prep" pops and goes.
func _on_day_intro_requested(day: int) -> void:
	var generation := _open()
	if not await _play_overlay("%s %d" % [GameTerms.DAY, day], generation):
		return
	EventBus.day_intro_landed.emit(day)
	if not await _gap(generation):
		return
	if not await _play_overlay(RoundFlow.PREP_TITLE, generation):
		return
	if not await _gap(generation):
		return
	_finish_day()


## Service and Night: one overlay.
func _on_phase_intro_requested(title: String) -> void:
	var generation := _open()
	if await _play_overlay(title, generation):
		_finish_phase()


func _open() -> int:
	_generation += 1
	_player.speed_scale = GameClock.game_speed
	_player.play(&"RESET")
	_player.advance(0.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	show()
	return _generation


## Plays one overlay with text. False when a newer intro took over meanwhile.
func _play_overlay(text: String, generation: int) -> bool:
	_prepare_overlay(text)
	_player.stop(true)
	_player.speed_scale = GameClock.game_speed
	_player.play(OVERLAY)
	_player.advance(0.0)
	await AnimationWait.finished(_player, OVERLAY)
	return generation == _generation


func _gap(generation: int) -> bool:
	var tween := create_tween()
	tween.tween_interval(GAP_DURATION / GameClock.game_speed)
	await TweenWait.finished(self, tween)
	return generation == _generation


func _prepare_overlay(text: String) -> void:
	_title.text = text
	AudioManager.play_sfx(UISounds.CARD_REVEAL)


func _finish_day() -> void:
	_close()
	EventBus.day_intro_finished.emit()


func _finish_phase() -> void:
	_close()
	EventBus.phase_intro_finished.emit()


func _close() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
