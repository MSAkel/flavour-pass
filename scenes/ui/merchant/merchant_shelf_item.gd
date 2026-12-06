class_name MerchantShelfItem
extends Control

## What a Merchant shelf bottle (CondimentShopItem) and shelf pack (PackShopItem) share: the
## select, buy and lock signals, the sold and locked state, and the buy tray that opens under the
## item when it is selected. Each subclass builds its own art and price and sets the fields below.

signal selected(item: MerchantShelfItem)
signal gold_purchase_requested(item: MerchantShelfItem)
signal lock_toggle_requested(item: MerchantShelfItem, locked: bool)

const MERCHANT_TRAY_HEIGHT := 44.0
const MERCHANT_TRAY_GAP := 10.0

## Set by the subclass when it is ready.
var _lock_icon: TextureRect
var _purchase_tray: MerchantPurchaseTray
var _tray_gap: Control
## Height and width of the item without its tray.
var _shelf_size := Vector2.ZERO

var _sold := false
var _locked := false
var _chosen := false


func is_sold() -> bool:
	return _sold


## Locked items survive rerolls and stay stocked into the next day.
func set_merchant_locked(locked: bool) -> void:
	_locked = locked
	_lock_icon.visible = locked
	_purchase_tray.set_locked(locked)


## Move focus onto the buy row after this item is selected. False when the tray is hidden.
func focus_purchase_tray() -> bool:
	if not _purchase_tray.visible:
		return false
	return _purchase_tray.focus_first_enabled()


func refresh_affordability() -> void:
	_refresh()
	refresh_purchase_tray()


## Subclasses redraw their price and art here.
func _refresh() -> void:
	pass


## Subclasses decide whether the buy button is enabled here.
func refresh_purchase_tray() -> void:
	pass


func _update_layout_height() -> void:
	var height := _shelf_size.y
	if _purchase_tray.visible:
		height += MERCHANT_TRAY_GAP + MERCHANT_TRAY_HEIGHT
	custom_minimum_size = Vector2(_shelf_size.x, height)
	size.y = height


func _on_gold_purchase_pressed() -> void:
	gold_purchase_requested.emit(self)


func _on_lock_toggled(locked: bool) -> void:
	lock_toggle_requested.emit(self, locked)


func _on_gui_input(event: InputEvent) -> void:
	if _sold:
		return
	if event.is_action_pressed("ui_accept"):
		selected.emit(self)
		accept_event()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selected.emit(self)
		accept_event()
