class_name UiText
extends RefCounted

## Text size rules and the Text size setting (GameSettings.text_scale, 100% or 125%).
##
## Sizes at 100%: 18 for text a player reads during play (theme default, BodyLabel), 14 as the hard
## minimum for minor labels (SmallLabel). The layout is 1920x1080, so a 1280x800 screen shows them at
## 2/3: 12 and 9.3 px. Text size scales text only, never the layout.
##
## Applying a scale touches three kinds of size, all from their base (100%) value:
## - the project theme (main_theme.tres): every font size in it, including the type variations;
## - font size overrides set in a scene: kept as the node's base when it enters the tree;
## - sizes set in code: UiText.set_font_size(control, name, base) keeps them scaled; code that fits
##   text itself (card faces, the rating panel) uses UiText.size(base) and refits on
##   EventBus.text_scale_changed.

## Text never draws smaller than this at 100%, card faces included.
const MIN_SIZE := 14
## Text a player reads during play.
const BODY_SIZE := 18

const _BASE_META := &"ui_text_base_sizes"
const _APPLIED_META := &"ui_text_applied_sizes"
## Theme font size names a Control can override. Label, Button and LineEdit use font_size.
const _FONT_SIZE_NAMES: Array[StringName] = [
	&"font_size",
	&"normal_font_size",
	&"bold_font_size",
	&"italics_font_size",
	&"bold_italics_font_size",
	&"mono_font_size",
]

static var _scale: float = 1.0
static var _theme_base_sizes: Dictionary = {}
static var _theme_base_default: int = -1
static var _tracking: bool = false


## A size set in code, at the current Text size. base is its size at 100%.
static func size(base: int) -> int:
	return roundi(float(base) * _scale)


## Float version, for sizes that tween.
static func sizef(base: float) -> float:
	return base * _scale


static func get_scale() -> float:
	return _scale


## Size at 100% of one of the control's font sizes: its scene or set_font_size base, else the
## theme's value divided by the current scale. Read it before code overrides the size.
static func base_size(control: Control, name: StringName = &"font_size") -> int:
	if control.has_meta(_BASE_META):
		var bases: Dictionary = control.get_meta(_BASE_META)
		if bases.has(name):
			return int(bases[name])
	return roundi(float(control.get_theme_font_size(name)) / _scale)


## Sets a font size override from code: base is the size at 100%. The control keeps it at the
## current Text size from then on, with no signal to handle.
static func set_font_size(control: Control, name: StringName, base: int) -> void:
	var bases: Dictionary = control.get_meta(_BASE_META, {})
	var applied: Dictionary = control.get_meta(_APPLIED_META, {})
	var scaled := size(base)
	bases[name] = base
	applied[name] = scaled
	control.set_meta(_BASE_META, bases)
	control.set_meta(_APPLIED_META, applied)
	control.add_theme_font_size_override(name, scaled)


## Sets the scale and applies it to the theme and to every scene override in the tree.
## GameSettings calls this; it emits nothing, so it is safe before the autoloads exist.
static func apply_scale(value: float) -> void:
	_scale = value
	_track_scene_overrides()
	_apply_theme_scale()
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	for node in tree.root.find_children("*", "Control", true, false):
		_scale_overrides(node as Control)
	# Project theme edits don't reach controls that cached their theme values.
	tree.root.propagate_notification(Control.NOTIFICATION_THEME_CHANGED)


static func _apply_theme_scale() -> void:
	var theme := ThemeDB.get_project_theme()
	if theme == null:
		return
	if _theme_base_default < 0:
		_theme_base_default = theme.default_font_size
		for type_name in theme.get_font_size_type_list():
			for size_name in theme.get_font_size_list(type_name):
				_theme_base_sizes[[type_name, size_name]] = theme.get_font_size(size_name, type_name)
	if _theme_base_default > 0:
		theme.default_font_size = size(_theme_base_default)
	for key: Array in _theme_base_sizes:
		theme.set_font_size(key[1], key[0], size(int(_theme_base_sizes[key])))


## Every Control entering the tree keeps its scene overrides as base sizes and gets the current scale.
static func _track_scene_overrides() -> void:
	if _tracking:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	_tracking = true
	tree.node_added.connect(_on_node_added)


static func _on_node_added(node: Node) -> void:
	if node is Control:
		_scale_overrides(node as Control)


## Scales the control's scene overrides. A size code changed since (it no longer matches what this
## last applied) belongs to that code, which refits on EventBus.text_scale_changed.
static func _scale_overrides(control: Control) -> void:
	var bases: Dictionary
	var applied: Dictionary
	if control.has_meta(_BASE_META):
		bases = control.get_meta(_BASE_META)
		applied = control.get_meta(_APPLIED_META)
	else:
		bases = {}
		applied = {}
		for name in _FONT_SIZE_NAMES:
			if control.has_theme_font_size_override(name):
				bases[name] = control.get_theme_font_size(name)
		# Kept even when empty: an override code adds later is not a scene size.
		control.set_meta(_BASE_META, bases)
		control.set_meta(_APPLIED_META, applied)
	for name: StringName in bases:
		if applied.has(name) and control.get_theme_font_size(name) != int(applied[name]):
			continue
		if not control.has_theme_font_size_override(name):
			continue
		var scaled := size(int(bases[name]))
		applied[name] = scaled
		if control.get_theme_font_size(name) != scaled:
			control.add_theme_font_size_override(name, scaled)
