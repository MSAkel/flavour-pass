extends MealCard

## +1 Mult for each level of the Station it is served on.
const MULT_PER_LEVEL := 1.0


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var level := 0
	if tile != null and tile.map != null:
		level = StationManager.get_level(_get_segment_index(tile))
	return {"additive_mult": _get_production_amount() + MULT_PER_LEVEL * float(level)}
