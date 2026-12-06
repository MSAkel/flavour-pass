extends MealCard

## +3 Mult while a Side is placed on its Station and a Beverage was served earlier this Day.
const BONUS_MULT := 3.0


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var mult := _get_production_amount()
	if _has_side(tile) and _served_earlier_today(func(entry: Dictionary) -> bool:
			return int(entry.get("course", 0)) == Course.BEVERAGE) > 0:
		mult += BONUS_MULT
	return {"additive_mult": mult}


func _has_side(tile: BoardCell) -> bool:
	if tile == null or tile.map == null:
		return false
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, _get_segment_index(tile)):
		var meal := cell.active_tile_card as MealCard
		if meal != null and meal != self and StationManager.meal_is_course(meal, cell, Course.SIDE):
			return true
	return false
