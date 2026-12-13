extends TileCard

## +10 Flavour. Garnishes the Meal next to it (every adjacent Meal).


func _on_activate_tile_card(tile: BoardCell) -> void:
	# Premium: Garnishes each target once more, within each card's Garnish cap.
	var targets := _effect_preview_cards(tile)
	for _round in premium_bonus():
		targets.append_array(_effect_preview_cards(tile))
	_pay_kitchenware_output(tile, _garnish_targets(tile, targets))


func get_planned_preparations(tile: BoardCell) -> int:
	return _effect_preview_cards(tile).size()


func _effect_preview_cards(tile: BoardCell) -> Array[TileCard]:
	return _get_all_adjacent_tile_cards(tile, [TileCardType.MEAL])
