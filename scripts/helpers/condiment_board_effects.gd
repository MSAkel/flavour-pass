class_name CondimentBoardEffects
extends RefCounted

## Instant board edits that used to live on Utility hand cards.


## Bin It: destroys the placed card and gives nothing back. Its deck card is not touched, so it still
## comes back with the Day reshuffle. Counts as a destroy (Zero Waste, Deglaze) and a Ward stops it.
static func bin_it(tile: BoardCell) -> bool:
	var target := tile.active_tile_card
	if target == null:
		return false
	if not destroy_placed_at(tile, target):
		return false
	_show_text(tile, "Binned")
	return true



## Copies the placed card (at ★1) into the draw pile, shuffled in.
static func duplicate_order(tile: BoardCell) -> bool:
	if tile.active_tile_card == null:
		return false

	copy_placed_to_deck(tile.active_tile_card)
	_show_text(tile, "Copied!")
	return true


static func swap_spots(cell_a: BoardCell, cell_b: BoardCell) -> bool:
	if cell_a == null or cell_b == null or cell_a.map == null:
		return false
	if cell_a.active_tile_card == null or cell_b.active_tile_card == null:
		return false
	# Meals and Meal slots stay paired.
	if not cell_a.active_tile_card.can_place_on_tile(cell_b) or not cell_b.active_tile_card.can_place_on_tile(cell_a):
		_show_failure(cell_a)
		return false
	cell_a.map.swap_placed_tile_cards(cell_a, cell_b)
	_show_text(cell_a, "Swapped")
	_show_text(cell_b, "Swapped")
	return true


static func copy_placed_to_deck(source_card: TileCard) -> void:
	var deck_copy := DeckManager.make_deck_card(source_card)
	deck_copy.star_level = 1
	DeckManager.gain_card(deck_copy, DeckManager.Source.COPY)


## The one way a placed card gains stars: a merge, Star Anise (its effect_value, 2), Haute Cuisine,
## Flambé. The seated instance keeps its state and gains stars stars, with the shared star-gain effect.
## Every star a placed card gains goes through here. Premium cards take none. An Ingredient or
## Kitchenware that reaches TileCard.PREMIUM_STAR_LEVEL turns premium (its stars reset); a Meal's
## stars stop one short, since a Meal is premium only through its recipe (MealCard.is_premium_at).
## Returns the stars added.
static func star_up_placed_at(tile: BoardCell, stars: int = 1) -> int:
	var target := tile.active_tile_card
	if target == null or not target.can_take_stars():
		return 0
	# All or Nothing (perk): premium at once, or destroyed and out of the deck.
	if PerkManager.all_or_nothing_applies(target):
		return _all_or_nothing(tile, target)
	var added := PerkManager.stars_for_starring(maxi(stars, 1))
	if target is MealCard:
		added = mini(added, TileCard.PREMIUM_STAR_LEVEL - 1 - target.star_level)
		if added <= 0:
			return 0
	target.star_level += added
	RunLedger.record_stars_added(added)
	var turned_premium := false
	if not (target is MealCard) and target.star_level >= TileCard.PREMIUM_STAR_LEVEL:
		make_premium_at(tile)
		turned_premium = true
	tile.refresh_tile_card_visual_state()
	if PlaytestContext.skip_presentation:
		return added
	tile.play_star_gain()
	if turned_premium:
		_show_text(tile, "Premium!", Color(1.0, 0.84, 0.25, 1.0))
	else:
		_show_text(tile, "%s!" % TileCard.star_text(target.star_level), Color(1.0, 0.85, 0.2, 1.0))
	return added


static func _all_or_nothing(tile: BoardCell, target: TileCard) -> int:
	if PerkManager.all_or_nothing_destroys():
		var card_id := target.id
		if destroy_placed_at(tile, target):
			for deck_card: TileCard in DeckManager.all_cards():
				if deck_card.id == card_id:
					DeckManager.remove_card(deck_card)
					break
			_show_text(tile, "Lost!", Color(1.0, 0.45, 0.45, 1.0))
		return 0
	var added := TileCard.PREMIUM_STAR_LEVEL - target.star_level
	RunLedger.record_stars_added(maxi(added, 0))
	make_premium_at(tile)
	tile.refresh_tile_card_visual_state()
	if not PlaytestContext.skip_presentation:
		tile.play_star_gain()
		_show_text(tile, "Premium!", Color(1.0, 0.84, 0.25, 1.0))
	return maxi(added, 0)


## Turns the placed card premium for the run (its id, DeckManager.premium_ids) and resets its stars.
static func make_premium_at(tile: BoardCell) -> bool:
	var target := tile.active_tile_card if tile != null else null
	if target == null or target is MealCard or target.is_premium():
		return false
	DeckManager.make_premium(target.id)
	target.star_level = 1
	EventBus.card_turned_premium.emit(tile, target)
	if tile.map != null:
		tile.map.refresh_board_output_chips()
	return true


## The one Destroy rule: a Ward stops it, otherwise the card is counted and removed.
## Returns false when a Ward saved the card.
static func destroy_placed_at(source_tile: BoardCell, placed_card: TileCard) -> bool:
	if source_tile == null or source_tile.map == null or placed_card == null:
		return false
	if CondimentManager.try_prevent_destroy(placed_card):
		_show_text(source_tile, "Warded", Color(0.45, 0.88, 0.58, 1.0))
		return false
	source_tile.map.notify_card_destroyed(placed_card)
	RunLedger.record_card_destroyed(placed_card)
	source_tile.map.destroy_placed_tile_card(placed_card)
	AudioManager.play_sfx(UISounds.DESTROY)
	return true


static func _show_text(tile: BoardCell, text: String, color: Color = Color.WHITE) -> void:
	if tile == null or tile.map == null:
		return
	var pos := tile.map.floating_text_position_for_cell(tile.coordinates)
	tile.map.create_floating_text(pos, text, color)


static func _show_failure(tile: BoardCell) -> void:
	_show_text(tile, "Failed", Color(1.0, 0.45, 0.45, 1.0))
