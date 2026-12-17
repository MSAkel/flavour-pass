class_name CondimentBoardEffects
extends RefCounted

## Instant board edits that used to live on Utility hand cards.


## Bin It: destroys the placed card for good and gives nothing back (a board card is the card itself,
## not a copy of a deck card). Counts as a destroy (Zero Waste, Deglaze) and a Ward stops it.
static func bin_it(tile: BoardCell) -> bool:
	var target := tile.active_tile_card
	if target == null:
		return false
	if not destroy_placed_at(tile, target):
		return false
	_show_text(tile, "Binned")
	return true



## Copies the placed card (a regular copy, never upgraded) into the draw pile, shuffled in.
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


## Move Card: the card on from goes to the empty spot to.
static func move_card(from: BoardCell, to: BoardCell) -> bool:
	if from == null or to == null or from.map == null:
		return false
	if not from.map.move_placed_tile_card(from, to):
		_show_failure(from)
		return false
	_show_text(to, "Moved")
	return true


static func copy_placed_to_deck(source_card: TileCard) -> void:
	var deck_copy := DeckManager.make_deck_card(source_card)
	deck_copy.upgraded = false
	DeckManager.gain_card(deck_copy, DeckManager.Source.COPY)


## The one way a placed card is upgraded: a merge (a copy played onto it), Star Anise, Flambé,
## Haute Cuisine, Slow Prep. An Ingredient or Kitchenware is upgraded at once, with the shared
## upgrade effect; Meals and upgraded cards can't be upgraded. Returns true when the card was upgraded.
static func upgrade_placed_at(tile: BoardCell) -> bool:
	var target := tile.active_tile_card if tile != null else null
	if target == null or not target.can_upgrade():
		return false
	target.upgraded = true
	EventBus.card_upgraded.emit(tile, target)
	if tile.map != null:
		tile.map.refresh_board_output_chips()
	tile.refresh_tile_card_visual_state()
	if PlaytestContext.skip_presentation:
		return true
	tile.play_upgrade_effect()
	_show_text(tile, "Upgraded!", Color(1.0, 0.84, 0.25, 1.0))
	return true


## Takes the placed card off the board without destroying it: it goes back to the deck as a deck card
## (upgraded kept), on the pile destination names. A replacement sends it to the discard pile; Bad Review
## to the draw pile. Meals stay owned (MealManager) and join no pile.
static func return_placed_to_deck(tile: BoardCell, destination: DeckManager.Destination) -> void:
	var card := tile.active_tile_card if tile != null else null
	if card == null:
		return
	NightManager.forget_lock(tile.coordinates)
	if tile.map != null:
		# Takes it off and cancels its queued triggers; no destroy hooks run.
		tile.map.destroy_placed_tile_card(card)
	else:
		tile.remove_tile_card()
	if not (card is MealCard):
		DeckManager.return_from_board(card, destination)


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
