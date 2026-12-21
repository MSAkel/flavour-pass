class_name CardIconCondimentBadges
extends RefCounted

## Condiment fuse badges on a placed card and playing its condiment splash (CondimentSplash in
## card_icon_ui.tscn), split out of card_icon_ui.gd.
## CardIconUI keeps refresh_condiment_badges and play_condiment_splash and forwards here.

var _icon: CardIconUI
var _fuse_bar: HBoxContainer


func _init(icon: CardIconUI) -> void:
	_icon = icon


## Rebuilds the fuse badges for [param card] at [param coords].
##
## [CondimentManager] determines which fuses are active and their remaining turns;
## this class only creates their board presentation. Invalid catalog IDs are ignored.
func refresh(card: TileCard, coords: Vector2i) -> void:
	_ensure_fuse_ui()
	for child in _fuse_bar.get_children():
		child.queue_free()
	var badges := CondimentManager.get_badge_fuses(card, coords)
	_fuse_bar.visible = not badges.is_empty()
	for fuse in badges:
		var condiment := CondimentCatalog.get_by_id(str(fuse.get("condiment_id", "")))
		if condiment == null:
			continue
		_fuse_bar.add_child(_make_fuse_badge(condiment, int(fuse.get("remaining_turns", 0))))


func _make_fuse_badge(condiment: Condiment, turns: int) -> PanelContainer:
	# Olive well on the token face so the flask reads against grass and chip art.
	var well := PanelContainer.new()
	well.custom_minimum_size = Vector2(22, 22)
	well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	well.add_theme_stylebox_override("panel", _fuse_badge_style())

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(12, 12)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	icon.texture = condiment.icon
	icon.self_modulate = Color.WHITE
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	well.add_child(icon)

	if turns > 0:
		var count := Label.new()
		count.text = str(turns)
		UiText.set_font_size(count, &"font_size", UiText.MIN_SIZE)
		count.add_theme_color_override("font_color", Color(1, 0.95, 0.7, 1))
		count.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.04, 1))
		count.add_theme_constant_override("outline_size", 4)
		count.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		count.offset_left = -7.0
		count.offset_top = -7.0
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		well.add_child(count)
	return well


func _fuse_badge_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("536044")
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color("F7E9C4")
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_right = 8
	style.corner_radius_bottom_left = 8
	style.content_margin_left = 4
	style.content_margin_top = 4
	style.content_margin_right = 4
	style.content_margin_bottom = 4
	return style


## Bursts particles in [param color] when a condiment is applied or consumed.
func play_splash(color: Color) -> void:
	var splash := _icon.condiment_splash
	if splash == null:
		return
	splash.modulate = color
	splash.restart()
	splash.emitting = true


func _ensure_fuse_ui() -> void:
	# The badges are runtime-built so the base scene stays lightweight.
	if _fuse_bar != null:
		return
	_fuse_bar = HBoxContainer.new()
	_fuse_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fuse_bar.z_index = 3
	_fuse_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_fuse_bar.add_theme_constant_override("separation", 4)
	# Sit on the token face, just below the top edge and above the center art.
	_fuse_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_fuse_bar.offset_left = -32.0
	_fuse_bar.offset_top = 19.0
	_fuse_bar.offset_right = 32.0
	_fuse_bar.offset_bottom = 38.0
	if _icon._anim_target != null:
		_icon._anim_target.add_child(_fuse_bar)
	else:
		_icon.add_child(_fuse_bar)
