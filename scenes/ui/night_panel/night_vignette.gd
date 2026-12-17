extends ColorRect

## Night tint over the run screen: fades in when the Night starts and out when it ends.
## The look (colour, strength, falloff) is the shader's uniforms, set in night_vignette.tscn.

const FADE_IN := 0.9
const FADE_OUT := 0.6

var _tween: Tween


func _ready() -> void:
	hide()
	modulate.a = 0.0
	EventBus.night_started.connect(_fade_to.bind(1.0, FADE_IN))
	EventBus.night_ended.connect(_fade_to.bind(0.0, FADE_OUT))
	EventBus.run_state_loaded.connect(_on_run_state_loaded)


## A save restored outside the Night clears the tint at once (a Night restore emits night_started).
func _on_run_state_loaded() -> void:
	if not RoundFlow.is_in_night():
		_kill_tween()
		modulate.a = 0.0
		hide()


func _fade_to(alpha: float, duration: float) -> void:
	_kill_tween()
	if PlaytestContext.skip_presentation:
		modulate.a = alpha
		visible = alpha > 0.0
		return
	show()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", alpha, duration / maxf(GameClock.game_speed, 0.01)).set_trans(
		Tween.TRANS_SINE
	).set_ease(Tween.EASE_IN_OUT)
	if alpha <= 0.0:
		_tween.tween_callback(hide)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
