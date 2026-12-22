extends ColorRect

## Night tint over the run screen: fades in when the Night starts and out when it ends.
## The colours are the shader's night_color (multiplied) and the ShadowLift child's color (added),
## both set in night_vignette.tscn.

const FADE_IN := 0.9
const FADE_OUT := 0.6

var _tween: Tween
## How much of the tint shows, 0 to 1.
var _strength := 0.0:
	set(value):
		_strength = value
		# The multiply blend ignores alpha, so the shader fades itself; modulate fades ShadowLift.
		(material as ShaderMaterial).set_shader_parameter(&"strength", value)
		modulate.a = value


func _ready() -> void:
	hide()
	_strength = 0.0
	EventBus.night_started.connect(_fade_to.bind(1.0, FADE_IN))
	EventBus.night_ended.connect(_fade_to.bind(0.0, FADE_OUT))
	EventBus.run_state_loaded.connect(_on_run_state_loaded)


## A save restored outside the Night clears the tint at once (a Night restore emits night_started).
func _on_run_state_loaded() -> void:
	if not RoundFlow.is_in_night():
		_kill_tween()
		_strength = 0.0
		hide()


func _fade_to(strength: float, duration: float) -> void:
	_kill_tween()
	if PlaytestContext.skip_presentation:
		_strength = strength
		visible = strength > 0.0
		return
	show()
	_tween = create_tween()
	_tween.tween_property(self, "_strength", strength, duration / maxf(GameClock.game_speed, 0.01)).set_trans(
		Tween.TRANS_SINE
	).set_ease(Tween.EASE_IN_OUT)
	if strength <= 0.0:
		_tween.tween_callback(hide)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
