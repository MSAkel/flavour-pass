extends Control

## Center-screen phase overlay: a band across the screen with the phase name in it.
## The Day intro plays two overlays in a row: "Day N", then "Prep". The HUD's day label takes the new
## day once "Day N" has gone (day_intro_landed). RoundFlow holds Prep until the whole intro finishes.
## The same overlay announces the other phases (RoundFlow: Service, Night).
##
## Each overlay expands, holds, then shrinks: the band opens first and the title follows a beat later;
## on the way out the title shrinks first, then the band closes. Timings untuned.

const BAND_IN_DURATION := 0.28
## Edge lines sweep across a little slower than the band opens.
const LINE_IN_DURATION := 0.4
## How long after the band starts opening the title starts expanding.
const TITLE_DELAY := 0.12
const TITLE_IN_DURATION := 0.3
const HOLD_DURATION := 0.55
const TITLE_OUT_DURATION := 0.18
const BAND_OUT_DURATION := 0.22
## Short beat between "Day N" and "Prep", and after the last overlay before play resumes.
const GAP_DURATION := 0.08

@onready var _band: Control = %Band
@onready var _top_line: ColorRect = %TopLine
@onready var _bottom_line: ColorRect = %BottomLine
@onready var _title: Label = %TitleLabel

var _tween: Tween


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
	_open()
	_tween = create_tween()
	_append_overlay(_tween, "%s %d" % [GameTerms.DAY, day])
	_tween.tween_callback(func() -> void: EventBus.day_intro_landed.emit(day))
	_tween.tween_interval(_scaled(GAP_DURATION))
	_append_overlay(_tween, RoundFlow.PREP_TITLE)
	_tween.tween_interval(_scaled(GAP_DURATION))
	_tween.tween_callback(_finish_day)


## Service and Night: one overlay.
func _on_phase_intro_requested(title: String) -> void:
	_open()
	_tween = create_tween()
	_append_overlay(_tween, title)
	_tween.tween_callback(_finish_phase)


func _open() -> void:
	_kill_tween()
	_reset_closed()
	mouse_filter = Control.MOUSE_FILTER_STOP
	show()


## Adds one overlay to the sequence: band opens, title expands, hold, title shrinks, band closes.
func _append_overlay(tween: Tween, text: String) -> void:
	tween.tween_callback(_prepare_overlay.bind(text))

	var band_in := _scaled(BAND_IN_DURATION)
	var line_in := _scaled(LINE_IN_DURATION)
	var title_in := _scaled(TITLE_IN_DURATION)
	var title_delay := _scaled(TITLE_DELAY)
	# Opening: everything below runs together, the title on a delay.
	tween.tween_property(_band, "scale:y", 1.0, band_in).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(_top_line, "scale:x", 1.0, line_in).set_trans(Tween.TRANS_CUBIC).set_ease(
		Tween.EASE_OUT
	)
	tween.parallel().tween_property(_bottom_line, "scale:x", 1.0, line_in).set_trans(Tween.TRANS_CUBIC).set_ease(
		Tween.EASE_OUT
	)
	tween.parallel().tween_property(_title, "scale", Vector2.ONE, title_in).set_delay(title_delay).set_trans(
		Tween.TRANS_BACK
	).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(_title, "modulate:a", 1.0, title_in * 0.5).set_delay(title_delay)

	tween.tween_interval(_scaled(HOLD_DURATION))

	# Closing: the title shrinks away, then the band closes.
	var title_out := _scaled(TITLE_OUT_DURATION)
	var band_out := _scaled(BAND_OUT_DURATION)
	tween.tween_property(_title, "scale", Vector2.ZERO, title_out).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(_title, "modulate:a", 0.0, title_out).set_delay(title_out * 0.5)
	tween.tween_property(_band, "scale:y", 0.0, band_out).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(_band, "modulate:a", 0.0, band_out).set_delay(band_out * 0.5)


func _prepare_overlay(text: String) -> void:
	_title.text = text
	_reset_closed()
	AudioManager.play_sfx(UISounds.CARD_REVEAL)


## Band and title shrunk to nothing, pivots at their centers; the top line sweeps in from the right,
## the bottom line from the left.
func _reset_closed() -> void:
	_band.pivot_offset = _band.size * 0.5
	_band.scale = Vector2(1.0, 0.0)
	_band.modulate.a = 1.0
	_top_line.pivot_offset = Vector2(_top_line.size.x, 0.0)
	_top_line.scale = Vector2(0.0, 1.0)
	_bottom_line.pivot_offset = Vector2.ZERO
	_bottom_line.scale = Vector2(0.0, 1.0)
	_title.pivot_offset = _title.size * 0.5
	_title.scale = Vector2.ZERO
	_title.modulate.a = 0.0


func _finish_day() -> void:
	_close()
	EventBus.day_intro_finished.emit()


func _finish_phase() -> void:
	_close()
	EventBus.phase_intro_finished.emit()


func _close() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func _scaled(duration: float) -> float:
	return duration / GameClock.game_speed


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
