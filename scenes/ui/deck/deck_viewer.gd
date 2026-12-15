class_name DeckViewer
extends Control

## Full-screen overlay of cards. Clicking the deck pile opens it on the draw pile: the cards still to
## come this Day, shown sorted since the pile's order is hidden. The Merchant opens it in removal mode
## on the whole deck once the service is paid for (DeckManager.pay_for_removal): pick a card to take
## it out of the deck for good, or skip. Skipping keeps the Gold spent. The Sharpen Up event perk opens it
## in upgrade mode (open_upgrade): pick up to EventPerks.UPGRADE_PICKS cards that can still be upgraded. Cards are grouped into
## Ingredients, Kitchenware and Meals, each with a header and its own grid; an empty group hides.
## The layout lives in deck_viewer.tscn.

signal closed

const CARD_UI_SCENE := preload("uid://dt0t3awb0mejg")
const CARD_SCALE := 0.68
const CARD_BASE_SIZE := Vector2(214, 317)

enum Mode { VIEW, REMOVE, UPGRADE }

const REMOVE_TEXT := "Remove card"
const UPGRADE_TEXT := "Upgrade (%d/%d)"

var _mode := Mode.VIEW
var _selected: TileCard = null
var _selected_ui: CardUI = null
## Upgrade mode: the picked cards and their card UIs.
var _upgrade_picks: Array[TileCard] = []
var _upgrade_pick_uis: Array[CardUI] = []

@onready var _title: Label = %Title
@onready var _ingredient_header: Label = %IngredientHeader
@onready var _ingredient_grid: GridContainer = %IngredientGrid
@onready var _ingredient_gap: Control = %IngredientGap
@onready var _kitchenware_header: Label = %KitchenwareHeader
@onready var _kitchenware_grid: GridContainer = %KitchenwareGrid
@onready var _kitchenware_gap: Control = %KitchenwareGap
@onready var _meal_header: Label = %MealHeader
@onready var _meal_grid: GridContainer = %MealGrid
@onready var _meal_gap: Control = %MealGap
@onready var _empty_label: Label = %EmptyLabel
@onready var _remove_button: Button = %RemoveButton
@onready var _skip_button: Button = %SkipButton
@onready var _close_button: Button = %CloseButton


func _ready() -> void:
	add_to_group("deck_viewer")
	PadMenu.register(self, focus_default, is_gamepad_menu_active)
	hide()
	_remove_button.pressed.connect(_on_remove_pressed)
	_skip_button.pressed.connect(close)
	_close_button.pressed.connect(close)
	DeckManager.piles_changed.connect(func() -> void:
		if visible:
			_rebuild()
	)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	# View opened it from the run screen, so it closes it too (not the removal service's pick).
	if event.is_action_pressed("ui_cancel") 			or (_mode == Mode.VIEW and event.is_action_pressed(InputManager.ACTION_VIEW)):
		close()
		get_viewport().set_input_as_handled()


## InputManager menu hook.
func is_gamepad_menu_active() -> bool:
	return visible


## InputManager menu hook.
func focus_default() -> void:
	if visible:
		(_close_button if _mode == Mode.VIEW else _skip_button).grab_focus()


func open_view() -> void:
	_open(Mode.VIEW)


## The Merchant's removal service, already paid for. Closing it skips the removal.
func open_removal() -> void:
	_open(Mode.REMOVE)


## The Sharpen Up event perk's pick (PerkManager.resolve_upgrades). Closing it skips the upgrades.
func open_upgrade() -> void:
	_open(Mode.UPGRADE)


func is_open() -> bool:
	return visible


func close() -> void:
	if not visible:
		return
	hide()
	_selected = null
	_selected_ui = null
	if _mode == Mode.UPGRADE and PerkManager.pending_choice() == EventPerks.UPGRADE_TWO:
		# Closed without upgrading: the pick is given up.
		PerkManager.skip_choice()
	_upgrade_picks.clear()
	_upgrade_pick_uis.clear()
	AudioManager.play_sfx(UISounds.CLICK)
	closed.emit()


func _open(mode: Mode) -> void:
	_mode = mode
	_selected = null
	_selected_ui = null
	_upgrade_picks.clear()
	_upgrade_pick_uis.clear()
	show()
	move_to_front()
	_rebuild()
	if InputManager.is_using_gamepad():
		call_deferred("focus_default")


func _rebuild() -> void:
	for grid: GridContainer in [_ingredient_grid, _kitchenware_grid, _meal_grid]:
		for child in grid.get_children():
			grid.remove_child(child)
			child.queue_free()
	_selected_ui = null
	_upgrade_picks.clear()
	_upgrade_pick_uis.clear()
	var choosing := _mode != Mode.VIEW
	_remove_button.visible = choosing
	_remove_button.disabled = true
	_remove_button.text = UPGRADE_TEXT % [0, EventPerks.UPGRADE_PICKS] if _mode == Mode.UPGRADE else REMOVE_TEXT
	_skip_button.visible = choosing
	_close_button.visible = not choosing

	var cards: Array[TileCard] = []
	if _mode == Mode.REMOVE:
		cards = DeckManager.all_cards()
		_title.text = "Remove a card (%d in your deck)" % cards.size()
	elif _mode == Mode.UPGRADE:
		cards = PerkManager.upgradable_cards()
		_title.text = "Upgrade up to %d cards" % EventPerks.UPGRADE_PICKS
	else:
		cards = DeckManager.draw_pile_cards()
		_title.text = "Draw pile (%d cards)" % cards.size()
	_add_cards(cards)


func _add_cards(cards: Array[TileCard]) -> void:
	var sorted := cards.duplicate()
	sorted.sort_custom(func(a: TileCard, b: TileCard) -> bool:
		if a.type != b.type:
			return a.type < b.type
		return String(a.name) < String(b.name)
	)
	_empty_label.visible = sorted.is_empty()
	var counts := {}
	for card: TileCard in sorted:
		counts[card.type] = int(counts.get(card.type, 0)) + 1
	_show_group(_ingredient_header, _ingredient_grid, _ingredient_gap, "Ingredients",
		int(counts.get(TileCard.TileCardType.INGREDIENT, 0)))
	_show_group(_kitchenware_header, _kitchenware_grid, _kitchenware_gap, "Kitchenware",
		int(counts.get(TileCard.TileCardType.KITCHENWARE, 0)))
	_show_group(_meal_header, _meal_grid, _meal_gap, "Meals",
		int(counts.get(TileCard.TileCardType.MEAL, 0)))
	for card: TileCard in sorted:
		var slot := Control.new()
		slot.custom_minimum_size = CARD_BASE_SIZE * CARD_SCALE
		slot.mouse_filter = Control.MOUSE_FILTER_PASS
		_grid_for(card).add_child(slot)
		var card_ui: CardUI = CARD_UI_SCENE.instantiate()
		slot.add_child(card_ui)
		card_ui.scale = Vector2.ONE * CARD_SCALE
		card_ui.configure_interaction(CardUI.InteractionMode.PREVIEW if _mode == Mode.VIEW else CardUI.InteractionMode.CHOICE)
		card_ui.set_card(card)
		if _mode == Mode.REMOVE:
			card_ui.action_requested.connect(_on_card_chosen.bind(card))
		elif _mode == Mode.UPGRADE:
			card_ui.action_requested.connect(_on_upgrade_toggled.bind(card))


func _on_card_chosen(card_ui: CardUI, card: TileCard) -> void:
	if _selected_ui != null and is_instance_valid(_selected_ui):
		_selected_ui.modulate = Color.WHITE
	_selected = card
	_selected_ui = card_ui
	card_ui.modulate = Color(1.0, 0.7, 0.7)
	_remove_button.disabled = false
	AudioManager.play_sfx(UISounds.CLICK)


## Upgrade mode: a click picks the card, a second click drops it. The oldest pick makes room for a
## new one once UPGRADE_PICKS are picked.
func _on_upgrade_toggled(card_ui: CardUI, card: TileCard) -> void:
	var index := _upgrade_picks.find(card)
	if index >= 0:
		_upgrade_picks.remove_at(index)
		_upgrade_pick_uis.remove_at(index)
		card_ui.modulate = Color.WHITE
	else:
		if _upgrade_picks.size() >= EventPerks.UPGRADE_PICKS:
			var oldest := _upgrade_pick_uis[0]
			if is_instance_valid(oldest):
				oldest.modulate = Color.WHITE
			_upgrade_picks.remove_at(0)
			_upgrade_pick_uis.remove_at(0)
		_upgrade_picks.append(card)
		_upgrade_pick_uis.append(card_ui)
		card_ui.modulate = Color(1.0, 0.92, 0.6)
	_remove_button.text = UPGRADE_TEXT % [_upgrade_picks.size(), EventPerks.UPGRADE_PICKS]
	_remove_button.disabled = _upgrade_picks.is_empty()
	AudioManager.play_sfx(UISounds.CLICK)


func _on_remove_pressed() -> void:
	if _mode == Mode.UPGRADE:
		_confirm_upgrades()
		return
	if _selected == null or _mode != Mode.REMOVE:
		return
	if DeckManager.remove_card(_selected):
		AudioManager.play_sfx(UISounds.DESTROY)
		RunSaveManager.request_autosave()
	# One removal per payment.
	close()


func _confirm_upgrades() -> void:
	if _upgrade_picks.is_empty():
		return
	var picks := _upgrade_picks.duplicate()
	_upgrade_picks.clear()
	_upgrade_pick_uis.clear()
	PerkManager.resolve_upgrades(picks)
	close()


## Header text with the group's count. A group with no cards hides its header, grid and gap.
func _show_group(header: Label, grid: GridContainer, gap: Control, label: String, count: int) -> void:
	header.text = "%s (%d)" % [label, count]
	header.visible = count > 0
	grid.visible = count > 0
	gap.visible = count > 0


func _grid_for(card: TileCard) -> GridContainer:
	match card.type:
		TileCard.TileCardType.KITCHENWARE:
			return _kitchenware_grid
		TileCard.TileCardType.MEAL:
			return _meal_grid
	return _ingredient_grid
