extends MealCard

## +4 Mult while a Side is placed on its Station and a Beverage was served earlier this Day. x1.25 Mult
## if that Side is French Fries.
const BONUS_MULT := 4.0
const FRIES_ID := "french_fries"
const FRIES_XMULT := 1.25


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var mult := _get_production_amount()
	var out := {}
	var side := _side(tile)
	if side != null and _served_earlier_today(func(entry: Dictionary) -> bool:
			return int(entry.get("course", 0)) == Course.BEVERAGE) > 0:
		mult += BONUS_MULT
		if side.id == FRIES_ID:
			out["multiplicative_mult"] = FRIES_XMULT
	out["additive_mult"] = mult
	return out


## The Side placed on its Station, or null.
func _side(tile: BoardCell) -> MealCard:
	if tile == null or tile.map == null:
		return null
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, _get_segment_index(tile)):
		var meal := cell.active_tile_card as MealCard
		if meal != null and meal != self and StationManager.meal_is_course(meal, cell, Course.SIDE):
			return meal
	return null
