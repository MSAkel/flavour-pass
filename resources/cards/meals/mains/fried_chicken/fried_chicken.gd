extends MealCard

## +20 Flavour for each extra trigger a Deep Fryer on its Station gives this Turn, doubled while a
## Side is placed on its Station.
const FLAVOUR_PER_FRY := 20.0
const SIDE_SCALE := 2.0


func _meal_outputs(tile: BoardCell, preview: bool) -> Dictionary:
	var flavour := FLAVOUR_PER_FRY * float(_deep_fryer_triggers(tile, preview))
	if _has_side(tile):
		flavour *= SIDE_SCALE
	return {"flavour": int(round(flavour)), "additive_mult": _get_production_amount()}


func _has_side(tile: BoardCell) -> bool:
	if tile == null or tile.map == null:
		return false
	for cell: BoardCell in MealRules.meals_on_segment(tile.map, _get_segment_index(tile)):
		var meal := cell.active_tile_card as MealCard
		if meal != null and meal != self and StationManager.meal_is_course(meal, cell, Course.SIDE):
			return true
	return false
