class_name CardSellPanel
extends PanelContainer

## Bottom-left corner of the run screen: the current chef's portrait above the gold panel, with the
## End Hour button under them.
## The gold panel shows the player's gold. Techniques and condiments are sold from their own Sell
## button (click one to open it), not here. Hand cards can't be sold: the Merchant's removal
## service takes a card out of the deck.
## Hovering the portrait shows the chef's name and ability.

@onready var _art: TextureRect = %Art
@onready var _gold_label: Label = %GoldLabel

var _gold_counter: CountingNumber


func _ready() -> void:
	add_to_group("card_sell_panel")
	_gold_counter = CountingNumber.for_label(self, _gold_label)
	_gold_counter.snap_to(EconomyManager.amount)
	_show_chef_portrait()
	_art.mouse_entered.connect(_on_art_mouse_entered)
	_art.mouse_exited.connect(_on_art_mouse_exited)
	EventBus.gold_changed.connect(_on_gold_changed)
	EventBus.run_state_loaded.connect(_on_run_state_loaded)


## The bound chef's in-game portrait. Chefs without one fall back to their selection portrait.
func _show_chef_portrait() -> void:
	var chef := GameManager.selected_chef
	if chef == null:
		return
	var portrait := chef.get_ingame_portrait()
	if portrait != null:
		_art.texture = portrait


func _on_art_mouse_entered() -> void:
	var chef := GameManager.selected_chef
	if chef == null:
		return
	var ability := CardKeywordGlossary.to_plain(chef.speciality_description)
	EventBus.show_tooltip_above.emit("%s
%s" % [chef.display_name, ability], _art.get_global_rect())


func _on_art_mouse_exited() -> void:
	EventBus.toggle_tooltip.emit(false, "", Rect2())


func _on_gold_changed(amount: int) -> void:
	_gold_counter.play(amount)


func _on_run_state_loaded() -> void:
	_show_chef_portrait()
	_gold_counter.snap_to(EconomyManager.amount)


## Sells without a pointer check. The controller's Sell button uses this.
func sell_condiment(slot: int) -> bool:
	if CondimentManager.sell_slot(slot) < 0:
		return false
	AudioManager.play_sfx(UISounds.GOLD_GAINED)
	play_sell_pulse()
	return true


## Sells without a pointer check. The controller's Sell button uses this.
func sell_technique(slot: int) -> bool:
	if TechniqueManager.sell_technique(slot) < 0:
		return false
	AudioManager.play_sfx(UISounds.GOLD_GAINED)
	return true


## Pops the gold panel as the sold item's gold lands (its UiPunch child). The chef portrait stays as it is.
func play_sell_pulse() -> void:
	if PlaytestContext.skip_presentation:
		return
	($Stack/GoldPanel/Punch as UiPunch).punch()


## Screen rect of the chef portrait, where discarded cards fly into.
func get_portrait_rect() -> Rect2:
	return _art.get_global_rect()
