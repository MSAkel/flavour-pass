class_name Merchant
extends Control

const CARD_UI_SCENE := preload("uid://dt0t3awb0mejg")
const CONDIMENT_ITEM_SCENE := preload("res://scenes/ui/condiments/condiment_shop_item.tscn")
## Cards on the shelf before the chef's extra slots (shelf_card_count). Each slot rolls its kind
## (Ingredient, Kitchenware, Meal or Technique) by MerchantPacks.SHELF_KIND_WEIGHTS.
const MERCHANT_SHELF_CARD_COUNT := 3
const BASE_REROLL_COST := 5
## Leaving: the Merchant panel slides off the top of the screen, then the new Day's intro follows.
## Untuned.
const LEAVE_DURATION := 0.2

@onready var cards_grid: GridContainer = %CardsGridContainer
@onready var condiments_grid: HBoxContainer = %CondimentsGrid
@onready var packs_row: HBoxContainer = %PacksRow
@onready var gold_amount_label: Label = %GoldAmount
@onready var reroll_button: Button = %RerollButton
## Removal service: opens the deck viewer to take a card out of the deck for Gold.
@onready var _removal_button: Button = %RemovalButton
@onready var leave_button: Button = %LeaveButton
@onready var _content_panel: Panel = $ContainerPanel
## The whole shelf and side panel. Faded out while an opened pack is on screen.
@onready var _shop_panel: Control = $ContainerPanel/ShopPanel
@onready var _show_board_button: Button = $ContainerPanel/ShowBoardButton
@onready var _show_merchant_button: Button = $ShowMerchantButton

var _displayed_cards: Array[CardUI] = []
var _displayed_condiments: Array[CondimentShopItem] = []
## Bin It, always on the condiment shelf after the stock. Never sells out.
var _bin_it_item: CondimentShopItem = null
## Bin Its bought this visit: each one raises the next one's price (CondimentManager.bin_it_price).
var _bin_its_bought := 0
var _displayed_packs: Array[PackShopItem] = []
var _selected_card_ui: CardUI = null
var _selected_condiment_ui: CondimentShopItem = null
var _selected_pack_ui: PackShopItem = null
## Shown over the shelf while a bought pack waits for its keep-one pick.
var _pack_opening: PackOpening = null
## The opened pack awaiting a pick. Inactive when no pack is open. Saved, because the gold is spent
## when the pack opens.
var _pending_pack := PendingPack.new()
var _stock_reroll_count := 0
## Gold cost for the next merchant reroll. Climbs per reroll from difficulty Level 4. Resets when the shop opens.
var _reroll_cost := BASE_REROLL_COST
## Rerolls left this visit that cost nothing (Restaurateur). Reset when the shop opens.
var _free_rerolls_left := 0
## Pending shop snapshot applied the next time open() runs after a continue.
var _restore_state: Dictionary = {}
## True from open() until Leave. Independent of board-peek visibility.
var _session_open := false
## True while the Leave animation plays: the shop takes no more input.
var _leaving := false
var _leave_tween: Tween
## Fresh Board Each Day: the Merchant has no locks. The lock code stays for now, unreachable.
const STOCK_LOCKS_ENABLED := false

## Shelf slot -> locked Card. Locked items keep their slot through rerolls and later days.
var _locked_cards: Dictionary = {}
## Condiment shelf slot -> locked Condiment.
var _locked_condiments: Dictionary = {}
## Pack shelf slot -> locked MerchantPacks.Kind. A locked pack keeps its kind, not its cards.
var _locked_packs: Dictionary = {}


func _ready() -> void:
	add_to_group("run_merchant")
	PadMenu.register(self, focus_default, is_gamepad_menu_active, Callable(), is_board_view_active, set_board_view)
	hide()
	reroll_button.pressed.connect(_on_reroll_button_pressed)
	leave_button.pressed.connect(_on_leave_button_pressed)
	_removal_button.pressed.connect(_on_removal_button_pressed)
	DeckManager.piles_changed.connect(_update_removal_button)
	_show_board_button.pressed.connect(_on_show_board_button_pressed)
	_show_merchant_button.pressed.connect(_on_show_merchant_button_pressed)
	_pack_opening = PackOpening.new()
	_content_panel.add_child(_pack_opening)
	# Clicks follow tree order, not z_index, so the overlay must sit before the button to leave it usable.
	_content_panel.move_child(_pack_opening, _show_board_button.get_index())
	_pack_opening.card_kept.connect(_on_pack_card_kept)
	_pack_opening.skipped.connect(_on_pack_skipped)
	EventBus.gold_changed.connect(_on_currency_changed)
	EventBus.rerolls_changed.connect(_on_currency_changed)
	EventBus.condiment_belt_changed.connect(_on_currency_changed)
	# A freed technique slot re-enables Buy on the technique shelf card.
	EventBus.technique_roster_changed.connect(_on_currency_changed)
	EventBus.condiment_targeting_changed.connect(_on_condiment_targeting_changed)
	UiManager.show_merchant_panel.connect(open)
	# Picking up a controller mid-shop should place a focus ring without a re-open.
	InputManager.input_mode_changed.connect(_on_input_mode_changed)
	PadPrompt.attach(_show_board_button, InputManager.ACTION_ALT, PadPrompt.Side.LEFT)
	PadPrompt.attach(_show_merchant_button, InputManager.ACTION_ALT, PadPrompt.Side.LEFT)
	_update_currency_display()
	_update_reroll_button()
	_clear_selection()


func open() -> void:
	var restoring := not _restore_state.is_empty()
	var sold_card_indices: Array = []
	var sold_condiment_indices: Array = []
	var restored_cards: Array[Card] = []
	var restored_condiments: Array[Condiment] = []
	var restored_packs: Array[int] = []
	var sold_pack_indices: Array = []
	var pending_pack := PendingPack.new()
	_session_open = true
	_reset_leave_animation()
	_set_board_view(false)
	if restoring:
		_stock_reroll_count = int(_restore_state.get("stock_reroll_count", 0))
		_reroll_cost = int(_restore_state.get("reroll_cost", BASE_REROLL_COST))
		_free_rerolls_left = int(_restore_state.get("free_rerolls_left", 0))
		sold_card_indices = _restore_state.get("sold_indices", [])
		sold_condiment_indices = _restore_state.get("sold_condiment_indices", [])
		for entry: Dictionary in _restore_state.get("stock_cards", []):
			var card := _card_from_save(entry)
			if card != null:
				restored_cards.append(card)
		for entry: Variant in _restore_state.get("stock_condiments", []):
			var condiment := CondimentCatalog.get_by_id(str(entry))
			if condiment != null:
				restored_condiments.append(condiment)
		sold_pack_indices = _restore_state.get("sold_pack_indices", [])
		for entry: Variant in _restore_state.get("stock_packs", []):
			var pack_kind := MerchantPacks.kind_from_id(str(entry))
			if pack_kind >= 0:
				restored_packs.append(pack_kind)
		pending_pack = PendingPack.from_dict(_restore_state.get("pending_pack", {}) as Dictionary)
		_bin_its_bought = int(_restore_state.get("bin_its_bought", 0))
		_restore_state.clear()
	else:
		_bin_its_bought = 0
		_stock_reroll_count = 0
		_reroll_cost = BASE_REROLL_COST
		_free_rerolls_left = GameManager.chef.free_merchant_rerolls()
	cards_grid.columns = shelf_card_count()
	_update_reroll_button()
	UiManager.show_panel(self)
	await _refresh_merchant_stock(restored_cards, restored_condiments, restored_packs)
	_apply_sold_indices(sold_card_indices)
	_apply_sold_condiment_indices(sold_condiment_indices)
	_apply_sold_pack_indices(sold_pack_indices)
	_resume_pending_pack(pending_pack)
	_queue_focus()
	if restoring:
		return
	AudioManager.play_sfx(UISounds.MERCHANT_BELL)
	AudioManager.play_sfx(UISounds.MERCHANT_ENTRY)


func _input(event: InputEvent) -> void:
	if not visible or _leaving or get_viewport().is_input_handled():
		return
	if event.is_action_pressed(InputManager.ACTION_ALT):
		set_board_view(_content_panel.visible)
		get_viewport().set_input_as_handled()
		return
	if not _content_panel.visible:
		return
	# Back on a selected item drops the buy tray and returns focus to the shelf.
	if _has_selection() and event.is_action_pressed(&"ui_cancel"):
		_clear_selection()
		_queue_focus()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton \
			and event.pressed \
			and event.button_index == MOUSE_BUTTON_RIGHT:
		_hide_selected_tooltips()
		_clear_selection()
		get_viewport().set_input_as_handled()


func _on_input_mode_changed(using_gamepad: bool) -> void:
	if using_gamepad and visible:
		_queue_focus()


## InputManager menu hook. The board view hands input to the in-run controller.
func is_gamepad_menu_active() -> bool:
	return _content_panel.visible


## InputManager menu hook.
func focus_default() -> void:
	_focus_merchant()


func is_board_view_active() -> bool:
	return visible and not _content_panel.visible


func set_board_view(active: bool) -> void:
	if not visible or active == is_board_view_active():
		return
	AudioManager.play_sfx(UISounds.CLICK)
	_set_board_view(active)


func _has_selection() -> bool:
	return _selected_card_ui != null or _selected_condiment_ui != null or _selected_pack_ui != null


func _queue_focus() -> void:
	call_deferred("_focus_merchant")


## Places the gamepad focus ring on the most useful control for the current shop state.
## Mouse and keyboard players are left alone so no stray focus ring appears mid-run.
func _focus_merchant() -> void:
	if not visible or not InputManager.is_using_gamepad():
		return
	if not _content_panel.visible:
		# The board view belongs to the in-run controller. A focused button would eat its presses.
		get_viewport().gui_release_focus()
		return
	if _pack_opening.is_open():
		_pack_opening.focus_first()
		return
	if _selected_card_ui != null and _selected_card_ui.focus_purchase_tray():
		return
	if _selected_condiment_ui != null and _selected_condiment_ui.focus_purchase_tray():
		return
	if _selected_pack_ui != null and _selected_pack_ui.focus_purchase_tray():
		return
	for card_ui in _displayed_cards:
		if not card_ui.is_sold():
			card_ui.grab_focus()
			return
	for pack_ui in _displayed_packs:
		if not pack_ui.is_sold():
			pack_ui.grab_focus()
			return
	for condiment_ui in _displayed_condiments:
		if not condiment_ui.is_sold():
			condiment_ui.grab_focus()
			return
	leave_button.grab_focus()


func _on_show_board_button_pressed() -> void:
	_set_board_view(true)


func _on_show_merchant_button_pressed() -> void:
	_set_board_view(false)


## Hide the merchant overlay so the player can inspect the board and hand.
## Does not close the merchant or advance round flow.
func _set_board_view(active: bool) -> void:
	_content_panel.visible = not active
	_show_merchant_button.visible = active
	mouse_filter = Control.MOUSE_FILTER_IGNORE if active else Control.MOUSE_FILTER_STOP
	var hand := get_tree().get_first_node_in_group("run_hand") as Hand
	if hand != null:
		hand.set_peek(active)
	_queue_focus()


func _on_condiment_targeting_changed(slot_index: int) -> void:
	if not visible:
		return
	if slot_index >= 0:
		_set_board_view(true)


## Restored stock is shown as saved. Otherwise a fresh roll fills every unlocked slot.
## A reroll (include_packs false) leaves the packs as they are: only cards and condiments change.
func _refresh_merchant_stock(
	restored_cards: Array[Card] = [],
	restored_condiments: Array[Condiment] = [],
	restored_packs: Array[int] = [],
	include_packs: bool = true
) -> void:
	_clear_selection()
	await _display_merchant_cards(
		restored_cards if not restored_cards.is_empty() else _roll_card_stock()
	)
	if include_packs:
		await _display_merchant_packs(
			restored_packs if not restored_packs.is_empty() else _roll_pack_stock()
		)
	await _display_merchant_condiments(
		restored_condiments if not restored_condiments.is_empty() else _roll_condiment_stock()
	)


func _roll_card_stock() -> Array[Card]:
	var owned_technique_ids := TechniqueManager.owned_ids()
	var locked_tile_ids: Array[String] = []
	var excluded_technique_ids := owned_technique_ids.duplicate()
	for slot: int in _locked_cards.keys():
		var locked: Card = _locked_cards[slot]
		# Technique hired some other way cannot be bought twice.
		if locked is TechniqueCard and locked.id in owned_technique_ids:
			_locked_cards.erase(slot)
		elif locked is TileCard:
			locked_tile_ids.append(locked.id)
		else:
			excluded_technique_ids.append(locked.id)

	var locked_cards: Array[Card] = []
	for locked_card: Card in _locked_cards.values():
		locked_cards.append(locked_card)
	var drawn := draw_shelf_stock(_stock_reroll_count, locked_tile_ids, excluded_technique_ids, -1, locked_cards)
	var inventory: Array[Card] = []
	for slot in shelf_card_count():
		var item: Card = _locked_cards.get(slot, null)
		if item == null and not drawn.is_empty():
			item = drawn.pop_front()
		if item != null:
			inventory.append(item)
	return inventory


func _roll_condiment_stock() -> Array[Condiment]:
	var locked_ids: Array[String] = []
	for locked: Condiment in _locked_condiments.values():
		locked_ids.append(locked.id)
	var drawn: Array = draw_condiment_stock(_stock_reroll_count, locked_ids)
	var stock: Array[Condiment] = []
	for slot in CondimentManager.SHOP_STOCK:
		var item: Condiment = _locked_condiments.get(slot, null)
		if item == null and not drawn.is_empty():
			item = drawn.pop_front()
		if item != null:
			stock.append(item)
	return stock


## Locked packs keep their slot. Every other slot gets a fresh kind, never repeating one on the shelf.
func _roll_pack_stock() -> Array[int]:
	var locked_kinds: Array[int] = []
	for locked_kind: int in _locked_packs.values():
		locked_kinds.append(locked_kind)
	var drawn: Array = MerchantPacks.draw_kinds(_stock_reroll_count, locked_kinds)
	var stock: Array[int] = []
	for slot in MerchantPacks.SHELF_COUNT:
		var pack_kind: int = _locked_packs.get(slot, -1)
		if pack_kind < 0 and not drawn.is_empty():
			pack_kind = int(drawn.pop_front())
		if pack_kind >= 0:
			stock.append(pack_kind)
	return stock


#region Shelf and condiment stock rolls
# The rolls live in MerchantStock (merchant_stock.gd). These stay as the public entry points, so the
# playtest bot and the content check shop the same shelves.

## Cards on the shelf: the base count plus the chef's extra slots (no chef has any right now).
static func shelf_card_count() -> int:
	return MerchantStock.shelf_card_count()


## The shelf type a card counts as for MerchantStock.MAX_SHELF_CARDS_PER_KIND.
static func shelf_kind_of(card: Card) -> MerchantPacks.Kind:
	return MerchantStock.shelf_kind_of(card)


static func draw_shelf_stock(
	stock_reroll_count: int,
	exclude_tile_ids: Array[String] = [],
	exclude_technique_ids: Array[String] = [],
	count: int = -1,
	locked: Array[Card] = []
) -> Array[Card]:
	return MerchantStock.draw_shelf_stock(stock_reroll_count, exclude_tile_ids, exclude_technique_ids, count, locked)


static func draw_condiment_stock(
	stock_reroll_count: int,
	exclude_ids: Array[String] = []
) -> Array[Condiment]:
	return MerchantStock.draw_condiment_stock(stock_reroll_count, exclude_ids)

#endregion


const RESTOCK_OUT_TIME := 0.1
const RESTOCK_IN_TIME := 0.1
const RESTOCK_TILT := deg_to_rad(5.0)
const RESTOCK_SHRINK := Vector2(0.8, 0.8)

## True while a reroll's new stock is being shown, so it grows in instead of popping in.
var _animate_stock_in := false


func _restock_nodes(unlocked_only: bool) -> Array[Control]:
	var nodes: Array[Control] = []
	for i in _displayed_cards.size():
		if is_instance_valid(_displayed_cards[i]) and not (unlocked_only and _locked_cards.has(i)):
			nodes.append(_displayed_cards[i])
	for i in _displayed_condiments.size():
		if is_instance_valid(_displayed_condiments[i]) and not (unlocked_only and _locked_condiments.has(i)):
			nodes.append(_displayed_condiments[i])
	return nodes


## Old stock tilts and shrinks before it is replaced. Locked items stay put.
func _animate_stock_out() -> void:
	if PlaytestContext.skip_presentation:
		return
	var nodes := _restock_nodes(true)
	if nodes.is_empty():
		return
	var tween := create_tween().set_parallel(true)
	for i in nodes.size():
		var node: Control = nodes[i]
		node.pivot_offset = node.size * 0.5
		var tilt := RESTOCK_TILT * (1.0 if i % 2 == 0 else -1.0)
		tween.tween_property(node, "rotation", tilt, RESTOCK_OUT_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(node, "scale", RESTOCK_SHRINK, RESTOCK_OUT_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_property(node, "modulate:a", 0.0, RESTOCK_OUT_TIME)
	await tween.finished


## New stock starts small and tilted, then grows back to its full size and place.
func _animate_stock_new(node: Control, index: int, locked: bool) -> void:
	if not _animate_stock_in or locked or PlaytestContext.skip_presentation:
		return
	await get_tree().process_frame
	if not is_instance_valid(node):
		return
	node.pivot_offset = node.size * 0.5
	node.rotation = RESTOCK_TILT * (-1.0 if index % 2 == 0 else 1.0)
	node.scale = RESTOCK_SHRINK
	node.modulate.a = 0.0
	var tween := node.create_tween().set_parallel(true)
	tween.tween_property(node, "rotation", 0.0, RESTOCK_IN_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector2.ONE, RESTOCK_IN_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "modulate:a", 1.0, RESTOCK_IN_TIME * 0.6)


func _display_merchant_cards(inventory: Array[Card]) -> void:
	_displayed_cards.clear()

	for child in cards_grid.get_children():
		child.queue_free()

	await get_tree().process_frame

	for item in inventory:
		var card_ui: CardUI = CARD_UI_SCENE.instantiate()
		card_ui.custom_minimum_size = Vector2(230, CardUI.MERCHANT_STOCK_SLOT_HEIGHT)
		card_ui.configure_interaction(CardUI.InteractionMode.MERCHANT_STOCK)
		cards_grid.add_child(card_ui)
		card_ui.set_card(item)
		card_ui.action_requested.connect(_on_stock_card_selected)
		card_ui.gold_purchase_requested.connect(_on_stock_card_gold_purchase_requested)
		card_ui.lock_toggle_requested.connect(_on_stock_card_lock_toggled)
		card_ui.set_merchant_locked(_locked_cards.has(_displayed_cards.size()))
		_animate_stock_new(card_ui, _displayed_cards.size(), _locked_cards.has(_displayed_cards.size()))
		_displayed_cards.append(card_ui)


func _display_merchant_packs(stock: Array[int]) -> void:
	_displayed_packs.clear()
	for child in packs_row.get_children():
		child.queue_free()
	await get_tree().process_frame
	for pack_kind in stock:
		var item := PackShopItem.new()
		packs_row.add_child(item)
		item.configure(pack_kind as MerchantPacks.Kind)
		item.selected.connect(_on_stock_pack_selected)
		item.gold_purchase_requested.connect(_on_stock_pack_gold_purchase_requested)
		item.lock_toggle_requested.connect(_on_stock_pack_lock_toggled)
		item.set_merchant_locked(_locked_packs.has(_displayed_packs.size()))
		_displayed_packs.append(item)


func _display_merchant_condiments(stock: Array[Condiment]) -> void:
	_displayed_condiments.clear()
	for child in condiments_grid.get_children():
		child.queue_free()
	await get_tree().process_frame
	for condiment in stock:
		var item: CondimentShopItem = CONDIMENT_ITEM_SCENE.instantiate()
		condiments_grid.add_child(item)
		item.configure(condiment)
		item.selected.connect(_on_stock_condiment_selected)
		item.gold_purchase_requested.connect(_on_stock_condiment_gold_purchase_requested)
		item.lock_toggle_requested.connect(_on_stock_condiment_lock_toggled)
		item.set_merchant_locked(_locked_condiments.has(_displayed_condiments.size()))
		_animate_stock_new(item, _displayed_condiments.size() + 1, _locked_condiments.has(_displayed_condiments.size()))
		_displayed_condiments.append(item)
	if CondimentManager.BIN_IT_UI_HIDDEN:
		return
	_bin_it_item = CONDIMENT_ITEM_SCENE.instantiate()
	condiments_grid.add_child(_bin_it_item)
	_bin_it_item.configure_bin_it(CondimentManager.bin_it, CondimentManager.bin_it_price(_bin_its_bought))
	_bin_it_item.selected.connect(_on_stock_condiment_selected)
	_bin_it_item.gold_purchase_requested.connect(_on_stock_condiment_gold_purchase_requested)


func _on_stock_card_selected(card_ui: CardUI) -> void:
	if card_ui.is_sold():
		return
	_clear_condiment_selection()
	_clear_pack_selection()
	if _selected_card_ui != null and _selected_card_ui != card_ui:
		_selected_card_ui.set_merchant_selected(false)
	_selected_card_ui = card_ui
	_selected_card_ui.set_merchant_selected(true)
	_refresh_selected_purchase_tray()
	_queue_focus()


func _on_stock_condiment_selected(item: CondimentShopItem) -> void:
	if item.is_sold():
		return
	_clear_card_selection()
	_clear_pack_selection()
	if _selected_condiment_ui != null and _selected_condiment_ui != item:
		_selected_condiment_ui.set_merchant_selected(false)
	_selected_condiment_ui = item
	_selected_condiment_ui.set_merchant_selected(true)
	_refresh_selected_purchase_tray()
	_queue_focus()


func _on_stock_pack_selected(item: PackShopItem) -> void:
	if item.is_sold():
		return
	_clear_card_selection()
	_clear_condiment_selection()
	if _selected_pack_ui != null and _selected_pack_ui != item:
		_selected_pack_ui.set_merchant_selected(false)
	_selected_pack_ui = item
	_selected_pack_ui.set_merchant_selected(true)
	_refresh_selected_purchase_tray()
	_queue_focus()


func _on_stock_card_gold_purchase_requested(card_ui: CardUI) -> void:
	if _selected_card_ui != card_ui:
		return
	_complete_purchase()


func _on_stock_condiment_gold_purchase_requested(item: CondimentShopItem) -> void:
	if _selected_condiment_ui != item:
		return
	_complete_purchase()


func _on_stock_pack_gold_purchase_requested(item: PackShopItem) -> void:
	if _selected_pack_ui != item:
		return
	_complete_purchase()


func _on_stock_pack_lock_toggled(item: PackShopItem, locked: bool) -> void:
	if not STOCK_LOCKS_ENABLED:
		return
	var slot := _displayed_packs.find(item)
	if slot < 0 or item.is_sold():
		return
	if locked:
		_locked_packs[slot] = item.kind
	else:
		_locked_packs.erase(slot)
	item.set_merchant_locked(locked)
	AudioManager.play_sfx(UISounds.CLICK)
	RunSaveManager.request_autosave()


func _on_stock_card_lock_toggled(card_ui: CardUI, locked: bool) -> void:
	if not STOCK_LOCKS_ENABLED:
		return
	var slot := _displayed_cards.find(card_ui)
	if slot < 0 or card_ui.is_sold():
		return
	if locked:
		_locked_cards[slot] = card_ui.card
	else:
		_locked_cards.erase(slot)
	card_ui.set_merchant_locked(locked)
	AudioManager.play_sfx(UISounds.CLICK)
	RunSaveManager.request_autosave()


func _on_stock_condiment_lock_toggled(item: CondimentShopItem, locked: bool) -> void:
	if not STOCK_LOCKS_ENABLED:
		return
	var slot := _displayed_condiments.find(item)
	if slot < 0 or item.is_sold():
		return
	if locked:
		_locked_condiments[slot] = item.condiment
	else:
		_locked_condiments.erase(slot)
	item.set_merchant_locked(locked)
	AudioManager.play_sfx(UISounds.CLICK)
	RunSaveManager.request_autosave()


func _complete_purchase() -> void:
	if _selected_pack_ui != null:
		_complete_pack_purchase()
		return
	if _selected_condiment_ui != null:
		_complete_condiment_purchase()
		return
	if _selected_card_ui == null or _selected_card_ui.is_sold():
		return

	var card: Card = _selected_card_ui.card
	var gold_price := _selected_card_ui.price
	if not EconomyManager.can_afford(gold_price):
		return
	if not card.get_purchase_block_reason().is_empty():
		return
	EconomyManager.remove(gold_price)

	var shelf_rect := _selected_card_ui.get_global_rect()
	var face_rect := _selected_card_ui.card_face.get_global_rect()
	_locked_cards.erase(_displayed_cards.find(_selected_card_ui))
	_selected_card_ui.mark_sold()
	# Keep the control in the grid as an invisible, inert placeholder so the
	# remaining stock never shifts when an item is purchased.
	_hide_purchased_stock(_selected_card_ui)

	if card is TileCard:
		# Bought cards are shuffled into the draw pile.
		DeckManager.gain_card(card as TileCard, DeckManager.Source.MERCHANT)
		DeckToss.toss(card, face_rect, self)
	elif card is TechniqueCard:
		_seat_purchased_technique(card as TechniqueCard, shelf_rect)

	AudioManager.play_sfx(UISounds.MERCHANT_CARD_PURCHASED)
	_clear_selection()
	_update_reroll_button()
	# The bought card left the focus chain, so hand the ring to the next shelf item.
	_queue_focus()


## The technique member takes the first empty slot and flies there from its shelf card.
func _seat_purchased_technique(technique: TechniqueCard, shelf_rect: Rect2) -> void:
	var rail := get_tree().get_first_node_in_group("technique_rail")
	if rail != null:
		rail.set_next_arrival_origin(shelf_rect)
	TechniqueManager.add_technique(technique)
	CollectionStats.record_pick(CollectionStats.GROUP_TECHNIQUE, technique.id)


## Gold is spent when the pack opens. Its cards come from a draw seeded by the shelf slot,
## so the bot and a restored save both open the same pack.
func _complete_pack_purchase() -> void:
	if _selected_pack_ui == null or _selected_pack_ui.is_sold():
		return
	var pack := _selected_pack_ui
	if not MerchantPacks.get_purchase_block_reason(pack.kind).is_empty():
		return
	if not EconomyManager.can_afford(pack.price):
		return
	var slot := _displayed_packs.find(pack)
	var pack_center := pack.get_art_center()
	# Packs survive rerolls, so their contents are seeded by the visit, not the reroll count.
	var contents := MerchantPacks.draw_contents(pack.kind, 0, slot)
	# Nothing to open means nothing to charge for.
	if contents.is_empty():
		return
	EconomyManager.remove(pack.price)
	_locked_packs.erase(slot)
	pack.mark_sold()
	AudioManager.play_sfx(UISounds.MERCHANT_CARD_PURCHASED)
	_clear_selection()
	_open_pack(pack.kind, slot, contents, pack_center)
	_update_reroll_button()
	RunSaveManager.request_autosave()


## Shows an opened pack and records it, so quitting before the pick does not lose the gold.
## intro_from is the global center of the bought pack and plays the opening animation; a resumed
## save has none, so the shelf is just hidden.
func _open_pack(
	kind: MerchantPacks.Kind,
	slot: int,
	contents: Array[Card],
	intro_from: Vector2 = Vector2.INF
) -> void:
	var saved_cards: Array[Dictionary] = []
	for card in contents:
		saved_cards.append(_card_to_save(card))
	_pending_pack = PendingPack.create(MerchantPacks.id_of(kind), slot, saved_cards)
	var animate := intro_from != Vector2.INF and not PlaytestContext.skip_presentation
	if not animate:
		_shop_panel.modulate.a = 0.0
	_pack_opening.present(kind, contents, intro_from, _shop_panel)


## A save made mid-pick reopens the same pack.
func _resume_pending_pack(pending: PendingPack) -> void:
	if not pending.is_active():
		return
	var pack_kind := MerchantPacks.kind_from_id(pending.kind_id)
	var contents: Array[Card] = []
	for card_entry: Dictionary in pending.cards:
		var card := _card_from_save(card_entry)
		if card != null:
			contents.append(card)
	if pack_kind < 0 or contents.is_empty():
		return
	_open_pack(pack_kind as MerchantPacks.Kind, pending.slot, contents)


func _on_pack_card_kept(card: Card, shelf_rect: Rect2) -> void:
	_pending_pack = PendingPack.new()
	if card is TileCard:
		DeckManager.gain_card(card as TileCard, DeckManager.Source.PACK)
		DeckToss.toss(card, shelf_rect, self)
	elif card is TechniqueCard:
		_seat_purchased_technique(card as TechniqueCard, shelf_rect)
	AudioManager.play_sfx(UISounds.MERCHANT_CARD_PURCHASED)
	_after_pack_closed()


func _on_pack_skipped() -> void:
	_pending_pack = PendingPack.new()
	AudioManager.play_sfx(UISounds.CLICK)
	_after_pack_closed()


func _after_pack_closed() -> void:
	if PlaytestContext.skip_presentation:
		_shop_panel.modulate.a = 1.0
	else:
		create_tween().tween_property(_shop_panel, "modulate:a", 1.0, 0.25)
	_update_reroll_button()
	_queue_focus()
	RunSaveManager.request_autosave()


func _complete_condiment_purchase() -> void:
	if _selected_condiment_ui == null or _selected_condiment_ui.is_sold():
		return
	if _selected_condiment_ui == _bin_it_item:
		_complete_bin_it_purchase()
		return
	if not CondimentManager.can_add():
		return
	var gold_price := _selected_condiment_ui.price
	if not EconomyManager.can_afford(gold_price):
		return
	EconomyManager.remove(gold_price)
	# The bottle flies from the shelf into the belt slot it takes, as a bought Technique does.
	var belt := get_tree().get_first_node_in_group("condiment_belt") as CondimentBelt
	if belt != null:
		belt.set_next_arrival_origin(_selected_condiment_ui.get_icon_global_center())
	if not CondimentManager.add_condiment(_selected_condiment_ui.condiment):
		if belt != null:
			belt.set_next_arrival_origin(Vector2.INF)
		return
	CollectionStats.record_pick(CollectionStats.GROUP_CONDIMENT, _selected_condiment_ui.condiment.id)
	_locked_condiments.erase(_displayed_condiments.find(_selected_condiment_ui))
	_selected_condiment_ui.mark_sold()
	AudioManager.play_sfx(UISounds.MERCHANT_CARD_PURCHASED)
	_clear_selection()
	_update_reroll_button()
	# The bought bottle left the focus chain, so hand the ring to the next shelf item.
	_queue_focus()


## Bin It stays on the shelf: pay, gain one, and the next one costs more this visit.
func _complete_bin_it_purchase() -> void:
	var gold_price := _bin_it_item.price
	if not EconomyManager.can_afford(gold_price):
		return
	EconomyManager.remove(gold_price)
	_bin_its_bought += 1
	CondimentManager.add_bin_it(1)
	_bin_it_item.set_price(CondimentManager.bin_it_price(_bin_its_bought))
	AudioManager.play_sfx(UISounds.MERCHANT_CARD_PURCHASED)
	_refresh_selected_purchase_tray()
	RunSaveManager.request_autosave()


## Bin Its the bot buys: true when one was bought.
func buy_bin_it() -> bool:
	if _bin_it_item == null:
		return false
	_on_stock_condiment_selected(_bin_it_item)
	var before := CondimentManager.bin_it_count
	_complete_purchase()
	_clear_selection()
	return CondimentManager.bin_it_count > before


func _on_reroll_button_pressed() -> void:
	# An opened pack must be picked from or declined before the shelf changes.
	if _pack_opening.is_open():
		return
	if _free_rerolls_left > 0:
		_free_rerolls_left -= 1
	elif not PerkManager.use_merchant_reroll():
		# Banked free rerolls (the Haggler event perk) go before paid ones.
		if not EconomyManager.can_afford(_reroll_cost):
			return
		EconomyManager.remove(_reroll_cost)
		_reroll_cost += Difficulty.get_merchant_reroll_cost_step(GameManager.selected_difficulty)

	AudioManager.play_sfx(UISounds.CLICK)
	_stock_reroll_count += 1
	await _animate_stock_out()
	_animate_stock_in = true
	await _refresh_merchant_stock([], [], [], false)
	_animate_stock_in = false
	_update_reroll_button()
	# Fresh stock replaced the focused card, so re-seat the ring on the new grid.
	_queue_focus()
	RunSaveManager.request_autosave()


func _on_leave_button_pressed() -> void:
	if _pack_opening.is_open() or _leaving:
		return
	_set_board_view(false)
	_clear_selection()
	if not PlaytestContext.skip_presentation and is_visible_in_tree():
		await _play_leave_animation()
	_session_open = false
	hide()
	_reset_leave_animation()
	EventBus.merchant_closed.emit()


## The whole panel (shop and dim) slides up and off the screen.
func _play_leave_animation() -> void:
	_leaving = true
	_content_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	get_viewport().gui_release_focus()
	_leave_tween = create_tween()
	_leave_tween.tween_property(
		_content_panel, "position:y", -_content_panel.size.y, LEAVE_DURATION / GameClock.game_speed
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await _leave_tween.finished


## Puts the panel back in place after (or instead of) the Leave animation.
func _reset_leave_animation() -> void:
	if _leave_tween != null and _leave_tween.is_valid():
		_leave_tween.kill()
	_leave_tween = null
	_leaving = false
	_content_panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED
	_content_panel.position.y = 0.0


func _on_currency_changed(_new_amount: int = 0) -> void:
	_update_currency_display()
	for card_ui in _displayed_cards:
		card_ui.refresh_affordability()
	for condiment_ui in _displayed_condiments:
		condiment_ui.refresh_affordability()
	if _bin_it_item != null and is_instance_valid(_bin_it_item):
		_bin_it_item.refresh_affordability()
	for pack_ui in _displayed_packs:
		pack_ui.refresh_affordability()
	_update_reroll_button()
	_refresh_selected_purchase_tray()


## Right-click deselect closes the selected item's tooltip, even with the mouse still over it.
## Focus from the selecting click would otherwise keep it up after the mouse leaves.
func _hide_selected_tooltips() -> void:
	if _selected_card_ui != null:
		_selected_card_ui.hide_tooltips()
	# Condiments and packs share one tooltip. Leave it alone when another bottle or pack is
	# under the mouse: the tooltip on screen is that one's.
	var selected_item: Control = _selected_condiment_ui
	if selected_item == null:
		selected_item = _selected_pack_ui
	if selected_item == null:
		return
	var others: Array[Control] = []
	others.append_array(_displayed_condiments)
	if _bin_it_item != null and is_instance_valid(_bin_it_item):
		others.append(_bin_it_item)
	others.append_array(_displayed_packs)
	for other in others:
		if other == selected_item or not other.is_visible_in_tree():
			continue
		if other.get_global_rect().has_point(other.get_global_mouse_position()):
			return
	EventBus.toggle_tooltip.emit(false, "", Rect2())


func _clear_selection() -> void:
	_clear_card_selection()
	_clear_condiment_selection()
	_clear_pack_selection()


func _clear_card_selection() -> void:
	if _selected_card_ui != null:
		_selected_card_ui.set_merchant_selected(false)
	_selected_card_ui = null


func _clear_condiment_selection() -> void:
	if _selected_condiment_ui != null:
		_selected_condiment_ui.set_merchant_selected(false)
	_selected_condiment_ui = null


func _clear_pack_selection() -> void:
	if _selected_pack_ui != null:
		_selected_pack_ui.set_merchant_selected(false)
	_selected_pack_ui = null


func _refresh_selected_purchase_tray() -> void:
	if _selected_card_ui != null and not _selected_card_ui.is_sold():
		_selected_card_ui.refresh_purchase_tray()
	if _selected_condiment_ui != null and not _selected_condiment_ui.is_sold():
		_selected_condiment_ui.refresh_purchase_tray()
	if _selected_pack_ui != null and not _selected_pack_ui.is_sold():
		_selected_pack_ui.refresh_purchase_tray()


func _update_currency_display() -> void:
	gold_amount_label.text = str(EconomyManager.amount)


func _update_reroll_button() -> void:
	_update_removal_button()
	if _free_rerolls_left > 0 or PerkManager.merchant_rerolls > 0:
		reroll_button.text = "REROLL - FREE"
		reroll_button.disabled = false
		return
	reroll_button.text = "REROLL $%d" % _reroll_cost
	reroll_button.disabled = not EconomyManager.can_afford(_reroll_cost)


func _update_removal_button() -> void:
	_removal_button.text = "REMOVE A CARD - %d" % DeckManager.removal_price()
	_removal_button.disabled = (
		not DeckManager.can_remove_card()
		or not EconomyManager.can_afford(DeckManager.removal_price())
	)


func _on_removal_button_pressed() -> void:
	var viewer := get_tree().get_first_node_in_group("deck_viewer") as DeckViewer
	if viewer == null:
		return
	# The service is paid up front. Skipping the pick does not refund it.
	if not DeckManager.pay_for_removal():
		return
	AudioManager.play_sfx(UISounds.MERCHANT_CARD_PURCHASED)
	RunSaveManager.request_autosave()
	viewer.open_removal()


func capture_shop_state() -> Dictionary:
	var sold_indices: Array = []
	for index in _displayed_cards.size():
		if _displayed_cards[index].is_sold():
			sold_indices.append(index)
	var sold_condiment_indices: Array = []
	for index in _displayed_condiments.size():
		if _displayed_condiments[index].is_sold():
			sold_condiment_indices.append(index)
	var stock_cards: Array = []
	for card_ui in _displayed_cards:
		stock_cards.append(_card_to_save(card_ui.card))
	var stock_condiments: Array = []
	for item in _displayed_condiments:
		stock_condiments.append(item.condiment.id)
	var locked_cards: Array = []
	for slot: int in _locked_cards:
		var entry := _card_to_save(_locked_cards[slot])
		entry["slot"] = slot
		locked_cards.append(entry)
	var locked_condiments: Array = []
	for slot: int in _locked_condiments:
		var condiment: Condiment = _locked_condiments[slot]
		locked_condiments.append({"slot": slot, "id": condiment.id})
	var sold_pack_indices: Array = []
	var stock_packs: Array = []
	for index in _displayed_packs.size():
		stock_packs.append(MerchantPacks.id_of(_displayed_packs[index].kind))
		if _displayed_packs[index].is_sold():
			sold_pack_indices.append(index)
	var locked_packs: Array = []
	for slot: int in _locked_packs:
		locked_packs.append({"slot": slot, "id": MerchantPacks.id_of(_locked_packs[slot] as MerchantPacks.Kind)})
	return {
		"open": _session_open,
		"stock_reroll_count": _stock_reroll_count,
		"reroll_cost": _reroll_cost,
		"free_rerolls_left": _free_rerolls_left,
		"sold_indices": sold_indices,
		"sold_condiment_indices": sold_condiment_indices,
		"sold_pack_indices": sold_pack_indices,
		"stock_cards": stock_cards,
		"stock_condiments": stock_condiments,
		"stock_packs": stock_packs,
		"locked_cards": locked_cards,
		"locked_condiments": locked_condiments,
		"locked_packs": locked_packs,
		"pending_pack": _pending_pack.to_dict(),
		"bin_its_bought": _bin_its_bought,
	}


## Locks apply immediately because they outlive the shop visit that set them.
func apply_shop_state(state: Dictionary) -> void:
	_locked_cards.clear()
	_locked_condiments.clear()
	_locked_packs.clear()
	_pending_pack = PendingPack.new()
	if state.is_empty():
		_restore_state.clear()
		return
	for entry: Dictionary in state.get("locked_packs", []):
		var pack_kind := MerchantPacks.kind_from_id(str(entry.get("id", "")))
		if pack_kind >= 0:
			_locked_packs[int(entry.get("slot", -1))] = pack_kind
	for entry: Dictionary in state.get("locked_cards", []):
		var card := _card_from_save(entry)
		if card != null:
			_locked_cards[int(entry.get("slot", -1))] = card
	for entry: Dictionary in state.get("locked_condiments", []):
		var condiment := CondimentCatalog.get_by_id(str(entry.get("id", "")))
		if condiment != null:
			_locked_condiments[int(entry.get("slot", -1))] = condiment
	_restore_state = state.duplicate(true)


## What a saved shelf or pack card is. Saved by its SAVED_CARD_KIND_IDS name.
enum SavedCardKind { TILE, TECHNIQUE }
const SAVED_CARD_KIND_IDS: Array[String] = ["tile", "technique"]


static func _card_to_save(card: Card) -> Dictionary:
	var kind := SavedCardKind.TECHNIQUE if card is TechniqueCard else SavedCardKind.TILE
	return {"kind": SAVED_CARD_KIND_IDS[kind], "id": card.id}


static func _card_from_save(entry: Dictionary) -> Card:
	var card_id := str(entry.get("id", ""))
	var kind := SAVED_CARD_KIND_IDS.find(str(entry.get("kind", "")))
	var source: Card = (
		TechniqueCatalog.get_by_id(card_id)
		if kind == SavedCardKind.TECHNIQUE
		else CardCatalog.get_tile_card_by_id(card_id)
	)
	return source.duplicate(true) if source != null else null


## RoundFlow reopens the merchant. This covers a save where the shop was visible
## while round flow was already idle.
func restore_open_if_needed() -> void:
	if _restore_state.is_empty():
		return
	if not bool(_restore_state.get("open", false)):
		_restore_state.clear()
		return
	if RoundFlow.get_step() == RoundFlow.Step.MERCHANT:
		return
	open()


func _apply_sold_indices(sold_indices: Array) -> void:
	for entry: Variant in sold_indices:
		var index := int(entry)
		if index < 0 or index >= _displayed_cards.size():
			continue
		_displayed_cards[index].mark_sold()
		_hide_purchased_stock(_displayed_cards[index])


func _apply_sold_condiment_indices(sold_indices: Array) -> void:
	for entry: Variant in sold_indices:
		var index := int(entry)
		if index < 0 or index >= _displayed_condiments.size():
			continue
		_displayed_condiments[index].mark_sold()


func _apply_sold_pack_indices(sold_indices: Array) -> void:
	for entry: Variant in sold_indices:
		var index := int(entry)
		if index < 0 or index >= _displayed_packs.size():
			continue
		_displayed_packs[index].mark_sold()


func _hide_purchased_stock(card_ui: CardUI) -> void:
	card_ui.modulate = Color(1.0, 1.0, 1.0, 0.0)
	card_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
