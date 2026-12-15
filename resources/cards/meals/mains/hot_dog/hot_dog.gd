extends MealCard

## +3 Mult if a Soda is placed on its Station.
const BONUS_MULT := 3.0
const SODA_ID := "soda"


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var mult := _get_production_amount()
	if _has_soda(tile):
		mult += BONUS_MULT
	return {"additive_mult": mult}


func _has_soda(tile: BoardCell) -> bool:
	if tile == null or tile.map == null:
		return false
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, _get_segment_index(tile)):
		var meal := cell.active_tile_card as MealCard
		if meal != null and meal != self and meal.id == SODA_ID:
			return true
	return false
