extends MealCard

## +2 Mult for each upgraded Ingredient or Kitchenware anywhere on the board. Untuned.
const MULT_PER_UPGRADED := 2.0


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var upgraded := 0
	if tile != null and tile.map != null:
		for cell: BoardCell in tile.map.get_all_cells_with_cards():
			if cell.active_tile_card.is_upgraded():
				upgraded += 1
	return {"additive_mult": _get_production_amount() + MULT_PER_UPGRADED * float(upgraded)}
