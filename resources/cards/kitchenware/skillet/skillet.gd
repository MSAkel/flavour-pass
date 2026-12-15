extends TileCard

## +10 Flavour. Triggers the Following 2 Ingredients again (twice when upgraded).

const TARGET_COUNT := 2


func _on_activate_tile_card(tile: BoardCell) -> void:
	var targets := _effect_preview_cards(tile)
	if targets.is_empty():
		failed_tile_card_text(tile)
		_pay_kitchenware_output(tile)
		return
	var given := 0
	var queued: Array[TileCard] = []
	for _round in 1 + upgrade_bonus():
		queued.append_array(targets)
	if _try_queue_tile_card_triggers(tile, queued):
		for target: TileCard in targets:
			_create_fired_floating_text(tile, target)
		given = queued.size()
	_pay_kitchenware_output(tile, given)


func get_planned_preparations(tile: BoardCell) -> int:
	return _effect_preview_cards(tile).size() * (1 + upgrade_bonus())


func _effect_preview_cards(tile: BoardCell) -> Array[TileCard]:
	# Double Time adds following Ingredients.
	var count := TARGET_COUNT + TechniqueManager.extra_retrigger_targets()
	var board := _board(tile)
	if board == null:
		return []
	return board.next_ingredients_on_station(tile, count)
