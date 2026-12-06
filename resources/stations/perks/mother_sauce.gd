extends StationPerk

## Mother Sauce: the first Next Station Meal served here each Hour Garnishes one Meal on each station
## on either side.


func on_meal_served(seg: int, meal_seg: int, tile: BoardCell, meal: MealCard) -> void:
	if meal_seg != seg or not StationManager.meal_gives_to_next_station(meal):
		return
	var state := StationManager.get_state(seg)
	if state.get("hour_mother_sauce", false):
		return
	state["hour_mother_sauce"] = true
	for side: int in StationManager.adjacent_segments(seg):
		for cell: BoardCell in StationManager.meal_cells(side):
			if StationManager.sauce_garnish(tile, meal, cell, cell.active_tile_card):
				break
