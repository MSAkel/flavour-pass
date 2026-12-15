extends TileCard

## +10 Flavour. Passed: the next Ingredient (2 when upgraded) on its Station also
## counts on the next Station down, for that Station's Meals (recipes and their effects). Its
## Flavour is only paid at home, and it does not count toward the lower Station's setup.
## The bottom Station has nowhere to pass. See KitchenwarePrep.

const TARGET_COUNT := 1


func _on_activate_tile_card(tile: BoardCell) -> void:
	var passed := _passed_cards(tile)
	if passed.is_empty():
		failed_tile_card_text(tile)
	for target: TileCard in passed:
		_create_targeted_ability_floating_text(tile, ICON_FLAVOUR, target)
	_pay_kitchenware_output(tile, passed.size())


func apply_board_prep(tile: BoardCell, board: BoardQuery) -> void:
	for target: TileCard in board.next_ingredients_on_station(tile, TARGET_COUNT + upgrade_bonus()):
		board.pass_card_down(tile, target)


func get_planned_preparations(tile: BoardCell) -> int:
	return _passed_cards(tile).size()


func get_trigger_preview_coords(hover_tile: BoardCell) -> Array[Vector2i]:
	return _coords_for_placed_tile_cards(hover_tile, _passed_cards(hover_tile))


## The Ingredient it passes, or nothing on the bottom Station.
func _passed_cards(tile: BoardCell) -> Array[TileCard]:
	var board := _board(tile)
	if board == null or _get_next_segment_index(tile) < 0:
		return []
	return board.next_ingredients_on_station(tile, TARGET_COUNT + upgrade_bonus())
