class_name PackOpening
extends PanelContainer

## Shown over the shelf after a pack is bought: its cards face up, keep one or take nothing.
## The merchant owns the rules (gold, saving, where the kept card goes). This only shows the choice.
## It lives inside the merchant's content panel, so Show Board hides it with the shelf.

signal card_kept(card: Card, shelf_rect: Rect2)
signal skipped

const CARD_UI_SCENE := preload("uid://dt0t3awb0mejg")
const CARD_SCALE := 1.15
const CARD_BASE_SIZE := Vector2(214, 317)
const TITLE_COLOR := Color(0.97, 0.93, 0.8, 1.0)
const SUBTITLE_COLOR := Color(0.9, 0.82, 0.62, 1.0)
const WASH_ALPHA := 0.9
## Opening sequence: the pack flies to the middle while the shelf fades, bursts, and the cards emerge.
const PACK_FLY_TIME := 0.5
const PACK_FLY_SCALE := 1.25
const PACK_FADE_TIME := 0.16
const CARD_EMERGE_TIME := 0.5
const CARD_EMERGE_STAGGER := 0.08
const CARD_EMERGE_START_SCALE := 0.3
const TEXT_FADE_TIME := 0.2
const BURST_OVAL := Vector2(1.7, 1.0)
const BURST_COLOR := Color(1.0, 0.86, 0.5, 1.0)
const BURST_RING_TIME := 0.55

var _title: Label
var _subtitle: Label
var _row: HBoxContainer
var _skip_button: Button
var _card_uis: Array[CardUI] = []
var _wash: StyleBoxFlat
var _fx_layer: Control
var _intro_running := false
var _intro_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Drawn below the Show Board button (z 2). The merchant also orders it before the button for clicks.
	z_index = 1
	_wash = StyleBoxFlat.new()
	_wash.bg_color = Color(0.03, 0.05, 0.04, WASH_ALPHA)
	add_theme_stylebox_override("panel", _wash)
	_build()
	hide()


func is_open() -> bool:
	return visible


## Shows the cards of an opened pack. Replaces whatever was showing.
## With intro_from (the bought pack's global center) the opening plays: the pack flies to the middle
## while fade_out (the shelf) fades away, then bursts and the cards emerge. Without it, or in a bot
## run, the cards just appear.
func present(
	kind: MerchantPacks.Kind,
	cards: Array[Card],
	intro_from: Vector2 = Vector2.INF,
	fade_out: Control = null
) -> void:
	_stop_intro()
	_clear_cards()
	_title.text = MerchantPacks.display_name(kind)
	_subtitle.text = "Keep 1 of %d" % cards.size() if cards.size() > 1 else "Keep it"
	for card in cards:
		_add_card(card)
	_wash.bg_color.a = WASH_ALPHA
	show()
	if intro_from == Vector2.INF or PlaytestContext.skip_presentation:
		call_deferred("focus_first")
		return
	_play_intro(kind, intro_from, fade_out)


func close() -> void:
	_stop_intro()
	_clear_cards()
	hide()


func _stop_intro() -> void:
	_intro_running = false
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	_intro_tween = null
	for child in _fx_layer.get_children():
		child.queue_free()
	for label: Control in [_title, _subtitle, _skip_button]:
		label.modulate.a = 1.0
	_skip_button.disabled = false


func _play_intro(kind: MerchantPacks.Kind, from_center: Vector2, fade_out: Control) -> void:
	_intro_running = true
	_skip_button.disabled = true
	for label: Control in [_title, _subtitle, _skip_button]:
		label.modulate.a = 0.0
	for card_ui in _card_uis:
		card_ui.modulate.a = 0.0
	_wash.bg_color.a = 0.0
	# The slots only have their place once the row has been laid out.
	await get_tree().process_frame
	if not _intro_running:
		return

	var center := global_position + size * 0.5
	var ghost := TextureRect.new()
	ghost.texture = PackShopItem.ART[kind]
	ghost.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ghost.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ghost.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.size = PackShopItem.ART_SIZE
	ghost.pivot_offset = ghost.size * 0.5
	ghost.position = from_center - _fx_layer.global_position - ghost.size * 0.5
	_fx_layer.add_child(ghost)

	# 1. The pack flies to the middle, growing, while everything else fades out and arrives invisible.
	var fly_to := center - _fx_layer.global_position - ghost.size * 0.5
	_intro_tween = create_tween().set_parallel(true)
	_intro_tween.tween_property(ghost, "position", fly_to, PACK_FLY_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_intro_tween.tween_property(ghost, "scale", Vector2.ONE * PACK_FLY_SCALE, PACK_FLY_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if fade_out != null:
		_intro_tween.tween_property(fade_out, "modulate:a", 0.0, PACK_FLY_TIME) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_intro_tween.tween_property(_wash, "bg_color:a", WASH_ALPHA, PACK_FLY_TIME)
	await _intro_tween.finished
	if not _intro_running:
		return

	# 2. An oval burst from the pack; the pack fades away quickly.
	_spawn_burst(ghost.position + ghost.size * 0.5)
	_intro_tween = create_tween().set_parallel(true)
	_intro_tween.tween_property(ghost, "modulate:a", 0.0, PACK_FADE_TIME)
	_intro_tween.tween_property(ghost, "scale", Vector2.ONE * PACK_FLY_SCALE * 1.3, PACK_FADE_TIME)

	# 3. The cards come out of the pack and settle in their places.
	await get_tree().create_timer(PACK_FADE_TIME * 0.5).timeout
	if not _intro_running:
		return
	_intro_tween = create_tween().set_parallel(true)
	for i in _card_uis.size():
		var card_ui := _card_uis[i]
		var slot := card_ui.get_parent() as Control
		var start_scale := CARD_SCALE * CARD_EMERGE_START_SCALE
		var delay := CARD_EMERGE_STAGGER * i
		card_ui.position = _position_for_center(card_ui, center - slot.global_position, start_scale)
		card_ui.scale = Vector2.ONE * start_scale
		_intro_tween.tween_property(card_ui, "position", Vector2.ZERO, CARD_EMERGE_TIME) \
			.set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_intro_tween.tween_property(card_ui, "scale", Vector2.ONE * CARD_SCALE, CARD_EMERGE_TIME) \
			.set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_intro_tween.tween_property(card_ui, "modulate:a", 1.0, CARD_EMERGE_TIME * 0.4).set_delay(delay)
		_intro_tween.tween_callback(AudioManager.play_sfx.bind(UISounds.CARD_DRAW)).set_delay(delay)
	await _intro_tween.finished
	if not _intro_running:
		return

	# 4. Title and the skip button come in once the cards have settled.
	_intro_tween = create_tween().set_parallel(true)
	for label: Control in [_title, _subtitle, _skip_button]:
		_intro_tween.tween_property(label, "modulate:a", 1.0, TEXT_FADE_TIME)
	await _intro_tween.finished
	if not _intro_running:
		return
	_intro_running = false
	_skip_button.disabled = false
	focus_first()


## The local position that puts a card's visual center on `center` at the given scale.
func _position_for_center(card_ui: Control, center: Vector2, card_scale: float) -> Vector2:
	var card_size := card_ui.size if card_ui.size.x > 0.0 else CARD_BASE_SIZE
	return center - card_ui.pivot_offset - (card_size * 0.5 - card_ui.pivot_offset) * card_scale


func _spawn_burst(at: Vector2) -> void:
	var particles := CPUParticles2D.new()
	var dot := GradientTexture2D.new()
	dot.width = 24
	dot.height = 24
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var dot_gradient := Gradient.new()
	dot_gradient.set_color(0, Color.WHITE)
	dot_gradient.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = dot_gradient
	particles.texture = dot
	particles.position = at
	particles.scale = BURST_OVAL
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.amount = 48
	particles.lifetime = 0.75
	particles.direction = Vector2.RIGHT
	particles.spread = 180.0
	particles.gravity = Vector2.ZERO
	particles.initial_velocity_min = 220.0
	particles.initial_velocity_max = 400.0
	particles.damping_min = 160.0
	particles.damping_max = 260.0
	particles.scale_amount_min = 0.5
	particles.scale_amount_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, BURST_COLOR)
	ramp.set_color(1, Color(BURST_COLOR, 0.0))
	particles.color_ramp = ramp
	particles.finished.connect(particles.queue_free)
	_fx_layer.add_child(particles)
	particles.emitting = true

	for ring_index in 2:
		var ring := _BurstRing.new()
		ring.position = at
		ring.color = BURST_COLOR
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_layer.add_child(ring)
		var tween := ring.create_tween()
		tween.tween_interval(0.1 * ring_index)
		tween.tween_property(ring, "progress", 1.0, BURST_RING_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_callback(ring.queue_free)


## An expanding oval outline that thins and fades as it grows.
class _BurstRing extends Control:
	const START_RADIUS := 30.0
	const END_RADIUS := 360.0
	const OVAL := Vector2(1.7, 1.0)
	const POINTS := 64

	var color := Color.WHITE
	var progress := 0.0:
		set(value):
			progress = value
			queue_redraw()

	func _draw() -> void:
		if progress <= 0.0:
			return
		var radius := lerpf(START_RADIUS, END_RADIUS, progress)
		var outline := PackedVector2Array()
		for i in POINTS + 1:
			var angle := TAU * float(i) / float(POINTS)
			outline.append(Vector2(cos(angle) * OVAL.x, sin(angle) * OVAL.y) * radius)
		var faded := Color(color, 1.0 - progress)
		draw_polyline(outline, faded, lerpf(14.0, 2.0, progress), true)


## Gamepad focus lands on the first card. Mouse and keyboard players are left alone.
func focus_first() -> void:
	if not visible or not InputManager.is_using_gamepad():
		return
	if not _card_uis.is_empty():
		_card_uis[0].grab_focus()
	else:
		_skip_button.grab_focus()


func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(column)

	_title = Label.new()
	UiText.set_font_size(_title, &"font_size", 40)
	_title.add_theme_color_override("font_color", TITLE_COLOR)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_title)
	_subtitle = Label.new()
	UiText.set_font_size(_subtitle, &"font_size", 22)
	_subtitle.add_theme_color_override("font_color", SUBTITLE_COLOR)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_subtitle)

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 26)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(_row)

	_skip_button = Button.new()
	_skip_button.text = "Take nothing"
	_skip_button.custom_minimum_size = Vector2(240, 48)
	_skip_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiText.set_font_size(_skip_button, &"font_size", 21)
	_skip_button.pressed.connect(_on_skip_pressed)
	column.add_child(_skip_button)

	# Effects of the opening sit on top, free of the layout.
	_fx_layer = Control.new()
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fx_layer)


func _add_card(card: Card) -> void:
	# The slot reserves the scaled size; the card itself is visually scaled up.
	var slot := Control.new()
	slot.custom_minimum_size = CARD_BASE_SIZE * CARD_SCALE
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_child(slot)
	var card_ui: CardUI = CARD_UI_SCENE.instantiate()
	slot.add_child(card_ui)
	card_ui.scale = Vector2.ONE * CARD_SCALE
	card_ui.configure_interaction(CardUI.InteractionMode.CHOICE)
	card_ui.set_card(card)
	card_ui.action_requested.connect(_on_card_chosen)
	_card_uis.append(card_ui)


func _clear_cards() -> void:
	_card_uis.clear()
	for child in _row.get_children():
		_row.remove_child(child)
		child.queue_free()


func _on_card_chosen(card_ui: CardUI) -> void:
	if _intro_running:
		return
	var card := card_ui.card
	var rect := card_ui.get_global_rect()
	close()
	card_kept.emit(card, rect)


func _on_skip_pressed() -> void:
	if _intro_running:
		return
	close()
	skipped.emit()
