class_name PackShopItem
extends MerchantShelfItem

## Merchant shelf pack: its art and a price. The name and contents are in the tooltip. Opening it
## happens in PackOpening.
## Mirrors CondimentShopItem (select, lock, buy tray) and is built in code, so it has no scene.

const SIZE := Vector2(150, 140)
const ART_SIZE := Vector2(140, 112)
## The art grows a little while hovered, focused or selected.
const HOVER_SCALE := Vector2(1.08, 1.08)
const HOVER_DURATION := 0.1
## Pack art per MerchantPacks.Kind.
const ART: Array[Texture2D] = [
	preload("res://assets/icons/packs/produce_basket.png"),
	preload("res://assets/icons/packs/utensil_drawer.png"),
	preload("res://assets/icons/packs/recipe_box.png"),
	preload("res://assets/icons/packs/chef's_notebook.png"),
]
const TRAY_SCENE := preload("res://scenes/ui/merchant/merchant_purchase_tray.tscn")
const LOCK_TEXTURE := preload("res://assets/icons/others/lock.svg")

var kind: MerchantPacks.Kind = MerchantPacks.Kind.INGREDIENTS
var price: int = 0

var _price_label: Label
var _art: TextureRect
var _hovered := false
var _hover_tween: Tween


func _ready() -> void:
	_shelf_size = SIZE
	custom_minimum_size = SIZE
	size = SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	focus_entered.connect(_on_focus_entered)
	focus_exited.connect(_on_focus_exited)
	_build()
	_refresh()


func configure(new_kind: MerchantPacks.Kind) -> void:
	kind = new_kind
	price = MerchantPacks.price(kind)
	_refresh()


## Global center of the pack art, where its opening starts.
func get_art_center() -> Vector2:
	return _art.global_position + ART_SIZE * 0.5


func mark_sold() -> void:
	_sold = true
	set_merchant_locked(false)
	_chosen = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate = Color(1, 1, 1, 0.0)
	_purchase_tray.visible = false
	_purchase_tray.set_focusable(false)
	_tray_gap.visible = false
	focus_mode = Control.FOCUS_NONE
	if has_focus():
		release_focus()
	_update_layout_height()
	_apply_art_scale(false)
	_refresh()


func set_merchant_selected(active: bool) -> void:
	_chosen = active
	var show_tray := active and not _sold
	_tray_gap.visible = show_tray
	_purchase_tray.visible = show_tray
	if active:
		refresh_purchase_tray()
	# Buy buttons only enter the focus chain while their tray is on screen.
	_purchase_tray.set_focusable(show_tray)
	_update_layout_height()
	_apply_art_scale(true)
	_refresh()


func refresh_purchase_tray() -> void:
	var reason := MerchantPacks.get_purchase_block_reason(kind)
	_purchase_tray.set_block_reason(reason)
	_purchase_tray.set_gold_enabled(not _sold and reason.is_empty() and EconomyManager.can_afford(price))


func _build() -> void:
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	column.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(column)

	var chip := PanelContainer.new()
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel", _price_chip_style())
	column.add_child(chip)
	var chip_row := HBoxContainer.new()
	chip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip_row.add_theme_constant_override("separation", 4)
	chip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	chip.add_child(chip_row)
	_lock_icon = TextureRect.new()
	_lock_icon.texture = LOCK_TEXTURE
	_lock_icon.custom_minimum_size = Vector2(16, 16)
	_lock_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_lock_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_lock_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lock_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lock_icon.visible = false
	chip_row.add_child(_lock_icon)
	_price_label = Label.new()
	UiText.set_font_size(_price_label, &"font_size", UiText.BODY_SIZE)
	_price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip_row.add_child(_price_label)

	# The column would reset the art's scale, so it sits in a plain slot.
	var art_slot := Control.new()
	art_slot.custom_minimum_size = ART_SIZE
	art_slot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(art_slot)
	_art = TextureRect.new()
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_art.pivot_offset = ART_SIZE * 0.5
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_slot.add_child(_art)

	_tray_gap = Control.new()
	_tray_gap.custom_minimum_size = Vector2(0, MERCHANT_TRAY_GAP)
	_tray_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tray_gap.visible = false
	column.add_child(_tray_gap)
	_purchase_tray = TRAY_SCENE.instantiate() as MerchantPurchaseTray
	_purchase_tray.custom_minimum_size = Vector2(0, MERCHANT_TRAY_HEIGHT)
	_purchase_tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_purchase_tray.visible = false
	column.add_child(_purchase_tray)
	_purchase_tray.gold_purchase_pressed.connect(_on_gold_purchase_pressed)
	_purchase_tray.lock_toggled.connect(_on_lock_toggled)


func _refresh() -> void:
	if _art == null:
		return
	_art.texture = ART[kind]
	_price_label.text = MerchantShopStyling.format_price(price)
	var can_afford := EconomyManager.can_afford(price)
	_price_label.add_theme_color_override(
		"font_color",
		MerchantShopStyling.price_label_color(can_afford and not _sold)
	)


func _apply_art_scale(animate: bool) -> void:
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	var raised := not _sold and (_hovered or _chosen or has_focus())
	var target := HOVER_SCALE if raised else Vector2.ONE
	if not animate or not is_inside_tree():
		_art.scale = target
		return
	_hover_tween = create_tween()
	_hover_tween.tween_property(_art, "scale", target, HOVER_DURATION).set_trans(Tween.TRANS_SINE)


func _tooltip_text() -> String:
	return MerchantPacks.tooltip_text(kind)


func _on_mouse_entered() -> void:
	if _sold:
		return
	_hovered = true
	_apply_art_scale(true)
	AudioManager.play_condiment_hover()
	EventBus.show_tooltip_beside.emit(_tooltip_text(), get_global_rect())


func _on_mouse_exited() -> void:
	_hovered = false
	_apply_art_scale(true)
	# A focused pack keeps its tooltip so the gamepad cursor stays readable.
	if has_focus():
		return
	EventBus.toggle_tooltip.emit(false, "", Rect2())


func _on_focus_entered() -> void:
	if _sold:
		return
	_apply_art_scale(true)
	AudioManager.play_condiment_hover()
	EventBus.show_tooltip_beside.emit(_tooltip_text(), get_global_rect())


func _on_focus_exited() -> void:
	_apply_art_scale(true)
	EventBus.toggle_tooltip.emit(false, "", Rect2())


#region Styles

static func _price_chip_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	style.bg_color = Color(0.9098039, 0.8509804, 0.6901961, 1)
	style.set_border_width_all(1)
	style.border_color = Color(0.7882353, 0.6705883, 0.4196078, 1)
	style.set_corner_radius_all(7)
	style.shadow_color = Color(0, 0, 0, 0.22)
	style.shadow_size = 2
	return style

#endregion
