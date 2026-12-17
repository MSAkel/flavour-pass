class_name UnlockReveal
extends Control

## Shows what finished runs unlocked, one item at a time ("Unlocked", kind, icon, name, rules text),
## over a screen's background before the screen itself appears (main menu, chef selection). Continue
## moves to the next item; after the last one the screen leaves and finished fires. Looks live in the
## scene.

signal finished

const APPEAR_DURATION := 0.45
const LEAVE_DURATION := 0.22
## Where the panel starts (appear) and ends (leave), as an offset from its resting place and a scale.
const APPEAR_OFFSET := Vector2(0.0, 40.0)
const APPEAR_SCALE := Vector2(0.8, 0.8)
const LEAVE_SCALE := Vector2(1.06, 1.06)
## How long the host screen's parts take to fade in after the last item.
const SCREEN_FADE_IN_DURATION := 0.35

@onready var dim_overlay: ColorRect = %DimOverlay
@onready var panel: PanelContainer = %Panel
@onready var kind_label: Label = %KindLabel
@onready var icon_rect: TextureRect = %Icon
@onready var name_label: Label = %NameLabel
@onready var description_label: RichTextLabel = %DescriptionLabel
@onready var continue_button: Button = %ContinueButton

var _items: Array[UnlockedItem] = []
var _index := 0
var _busy := false
var _tween: Tween


func _ready() -> void:
	hide()
	PadMenu.register(self, focus_default)


## While it shows, keys and pad buttons it doesn't use never reach the screen behind (Back, page
## switches). It is its screen's last child, so it sees unhandled input first.
func _unhandled_input(event: InputEvent) -> void:
	if visible and not event is InputEventMouse:
		get_viewport().set_input_as_handled()


## InputManager menu hook.
func focus_default() -> void:
	if visible:
		continue_button.grab_focus()


## Shows CollectionStats' pending unlocks with screen_parts hidden, so only the background shows
## behind them, then clears them and fades screen_parts in. Returns once screen_parts start fading
## in; at once when nothing is pending.
func show_pending(screen_parts: Array[Control]) -> void:
	var pending := CollectionStats.get_pending_unlocks()
	if pending.is_empty():
		return
	for part: Control in screen_parts:
		part.hide()
	play.call_deferred(pending)
	await finished
	CollectionStats.clear_pending_unlocks()
	var fade := create_tween().set_parallel(true)
	for part: Control in screen_parts:
		part.modulate.a = 0.0
		part.show()
		fade.tween_property(part, "modulate:a", 1.0, SCREEN_FADE_IN_DURATION)


## True while the unlock screen is up or about to be.
func has_pending() -> bool:
	return visible or not CollectionStats.get_pending_unlocks().is_empty()


## Shows every item that has something to show, in order, then fires finished. With none it fires
## finished at once.
func play(items: Array[UnlockedItem]) -> void:
	_items.clear()
	for item: UnlockedItem in items:
		if _has_content(item):
			_items.append(item)
	_index = 0
	if _items.is_empty():
		finished.emit()
		return
	show()
	move_to_front()
	_fill(_items[0])
	_busy = true
	await _appear(true)
	_busy = false
	focus_default()


func _on_continue_button_pressed() -> void:
	if _busy:
		return
	_busy = true
	AudioManager.play_sfx(UISounds.CLICK)
	_index += 1
	var last := _index >= _items.size()
	await _leave(last)
	if last:
		hide()
		_busy = false
		finished.emit()
		return
	_fill(_items[_index])
	await _appear(false)
	_busy = false
	focus_default()


#region Content

func _has_content(item: UnlockedItem) -> bool:
	match item.kind:
		UnlockedItem.KIND_TECHNIQUE:
			return TechniqueCatalog.get_by_id(item.id) != null
		UnlockedItem.KIND_CHEF:
			return ChefRegistry.get_chef_by_id(item.id) != null
	return false


func _fill(item: UnlockedItem) -> void:
	match item.kind:
		UnlockedItem.KIND_TECHNIQUE:
			var technique := TechniqueCatalog.get_by_id(item.id)
			_set_content(GameTerms.TECHNIQUE, technique.name, technique.icon, technique.description)
		UnlockedItem.KIND_CHEF:
			var chef := ChefRegistry.get_chef_by_id(item.id)
			_set_content("Chef", chef.display_name, chef.icon, chef.speciality_description)


func _set_content(kind: String, title: String, icon: Texture2D, description: String) -> void:
	kind_label.text = kind
	name_label.text = title
	icon_rect.texture = icon
	icon_rect.visible = icon != null
	description_label.visible = not description.is_empty()
	description_label.text = "[center]%s[/center]" % CardKeywordGlossary.to_bbcode(description)

#endregion


#region Animation

## The panel rises, grows and fades in; the first time the dim overlay fades in with it.
func _appear(with_overlay: bool) -> void:
	_kill_tween()
	# Wait for the container to lay out the new content before scaling around its centre.
	await get_tree().process_frame
	panel.pivot_offset = panel.size * 0.5
	var resting := panel.position
	panel.position = resting + APPEAR_OFFSET
	panel.scale = APPEAR_SCALE
	panel.modulate.a = 0.0
	icon_rect.pivot_offset = icon_rect.size * 0.5
	icon_rect.scale = Vector2(0.4, 0.4)
	if with_overlay:
		dim_overlay.modulate.a = 0.0
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(panel, "position", resting, APPEAR_DURATION) \
		.set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	_tween.tween_property(panel, "scale", Vector2.ONE, APPEAR_DURATION) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(panel, "modulate:a", 1.0, APPEAR_DURATION * 0.6) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(icon_rect, "scale", Vector2.ONE, APPEAR_DURATION) \
		.set_delay(APPEAR_DURATION * 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if with_overlay:
		_tween.tween_property(dim_overlay, "modulate:a", 1.0, APPEAR_DURATION * 0.6)
	await _tween.finished


## The panel grows a little and fades out; the last time the dim overlay fades with it.
func _leave(with_overlay: bool) -> void:
	_kill_tween()
	panel.pivot_offset = panel.size * 0.5
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(panel, "scale", LEAVE_SCALE, LEAVE_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_property(panel, "modulate:a", 0.0, LEAVE_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if with_overlay:
		_tween.tween_property(dim_overlay, "modulate:a", 0.0, LEAVE_DURATION)
	await _tween.finished
	panel.scale = Vector2.ONE


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()

#endregion
