extends StationPerk

## Roast Dinner: while a Meat meal is being served on this station, Side meals on the next station
## gain output_scale.


func output_scale_elsewhere(seg: int, card_seg: int, tile: BoardCell, card: TileCard) -> float:
	var meal := card as MealCard
	if meal == null or card_seg != StationManager.next_segment(seg):
		return 1.0
	if not StationManager.meal_is_course(meal, tile, MealCard.Course.SIDE):
		return 1.0
	for cell: BoardCell in StationManager.meal_cells(seg):
		var roast := cell.active_tile_card as MealCard
		if roast.is_serving(cell) and StationManager.meal_in_family(roast, MealCard.Family.MEAT):
			return output_scale
	return 1.0
