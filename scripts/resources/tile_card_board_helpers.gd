class_name TileCardBoardHelpers
extends Card

## Floating text and board lookups shared by every TileCard, split out of tile_card.gd.
## TileCard extends this, so card scripts call these helpers as before.


#region --- Floating text helpers ---
func _create_floating_text(
	tile: BoardCell,
	text: String,
	color: Color = Color.WHITE,
	text_icon: Texture2D = null,
	target_icon: Texture2D = null,
	garnished: bool = false,
	multiplicative: bool = false
) -> void:
	var tile_pos := tile.map.floating_text_position_for_cell(tile.coordinates)
	tile.map.create_floating_text(tile_pos, text, color, text_icon, target_icon, garnished, multiplicative)


## Kitchenware target feedback as [ability icon] [target card icon].
func _create_targeted_ability_floating_text(
	tile: BoardCell,
	ability_icon: Texture2D,
	target: TileCard
) -> void:
	if target.icon == null:
		return
	_create_floating_text(tile, "", Color.WHITE, ability_icon, target.icon)


## Garnish feedback: the Garnish icon flies from this card to the target.
func _create_garnish_floating_text(tile: BoardCell, target: TileCard) -> void:
	_create_effect_flight(tile, TileCard.ICON_GARNISH, target)


## Retrigger feedback: the fire icon flies from this card to the target.
func _create_fired_floating_text(tile: BoardCell, target: TileCard) -> void:
	_create_effect_flight(tile, TileCard.ICON_FIRE, target)


## One icon per target, from the source card's spot to the target card's centre. Falls back to the
## old [icon][target] float when the target is not on the board.
func _create_effect_flight(tile: BoardCell, icon: Texture2D, target: TileCard) -> void:
	if tile == null or tile.map == null:
		return
	var target_tile := tile.map.get_cell_for_tile_card(target)
	if target_tile == null:
		_create_targeted_ability_floating_text(tile, icon, target)
		return
	tile.map.create_effect_flight(
		tile.map.floating_text_position_for_cell(tile.coordinates),
		tile.map.floating_text_position_for_cell(target_tile.coordinates),
		icon,
		target_tile
	)


## Shared activation blip for every fire, including misses with no float text.
func _play_trigger_sound() -> void:
	if PlaytestContext.skip_presentation:
		return
	AudioManager.play_card_trigger_chop()

#endregion --- Floating text helpers ---


#region --- Map query helpers ---
## Indexed board lookups for this activation. Null when the cell is not on a live map.
func _board(tile: BoardCell) -> BoardQuery:
	if tile == null or tile.map == null:
		return null
	return tile.map.query


func _get_all_placed_tile_cards(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.placed_cards(filter_type)


func _get_all_adjacent_tile_cards(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.adjacent_cards(tile, filter_type)


func _get_next_tile_cards_in_trigger_order(
	tile: BoardCell,
	count: int = 1,
	filter_type: Variant = null
) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.cards_relative_to_trigger_order(tile, count, false, filter_type)



func _get_segment_index(tile: BoardCell) -> int:
	if tile == null or tile.map == null:
		return -1
	return tile.map.get_segment_index(tile.coordinates)


func _get_segment_count(tile: BoardCell) -> int:
	if tile == null or tile.map == null:
		return 0
	return tile.map.get_segment_count()


func _get_next_segment_index(tile: BoardCell) -> int:
	var next_segment_index := _get_segment_index(tile) + 1
	if next_segment_index < 0 or next_segment_index >= _get_segment_count(tile):
		return -1
	return next_segment_index


func _get_all_tile_cards_on_same_segment(tile: BoardCell, filter_type: Variant = null) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.cards_on_same_segment(tile, filter_type)


func _cards_by_kind(tile: BoardCell, filter_kind: Variant, scope: TileCard.QueryScope) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.cards_by_kind(tile, filter_kind, scope)


func _filter_tile_cards_by_kind(cards: Array[TileCard], filter_kind: Variant) -> Array[TileCard]:
	var result: Array[TileCard] = []
	for card: TileCard in cards:
		if TileCard.matches_kind_filter(card, filter_kind):
			result.append(card)
	return result


func _coords_for_placed_tile_cards(tile: BoardCell, tile_cards: Array[TileCard]) -> Array[Vector2i]:
	var board := _board(tile)
	if board == null:
		return []
	return board.coords_for_cards(tile_cards)


func _coords_for_cards_by_kind(tile: BoardCell, filter_kind: Variant, scope: TileCard.QueryScope) -> Array[Vector2i]:
	return _coords_for_placed_tile_cards(tile, _cards_by_kind(tile, filter_kind, scope))


func _cell_for(tile: BoardCell, card: TileCard) -> BoardCell:
	var board := _board(tile)
	if board == null:
		return null
	return board.get_cell_for_card(card)

#endregion --- Map query helpers ---
