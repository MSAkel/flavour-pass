extends TileCard

## +10 Flavour. Garnishes the Following 2 Ingredients.

const TARGET_COUNT := 2


func _on_activate_tile_card(tile: BoardCell) -> void:
	# Upgraded: Garnishes each target once more, within each card's Garnish cap.
	var targets := _effect_preview_cards(tile)
	for _round in upgrade_bonus():
		targets.append_array(_effect_preview_cards(tile))
	_pay_kitchenware_output(tile, _garnish_targets(tile, targets))


func get_planned_preparations(tile: BoardCell) -> int:
	return _effect_preview_cards(tile).size()


func _effect_preview_cards(tile: BoardCell) -> Array[TileCard]:
	var board := _board(tile)
	if board == null:
		return []
	return board.next_ingredients_on_station(tile, TARGET_COUNT)
