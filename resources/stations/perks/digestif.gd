extends StationPerk

## Digestif: after a Dessert is served on an adjacent station, the next Beverage here is Garnished.


func on_meal_served(seg: int, meal_seg: int, tile: BoardCell, meal: MealCard) -> void:
	if not meal_seg in StationManager.adjacent_segments(seg):
		return
	if not StationManager.meal_is_course(meal, tile, MealCard.Course.DESSERT):
		return
	for cell: BoardCell in StationManager.meal_cells(seg):
		var drink := cell.active_tile_card as MealCard
		if StationManager.meal_is_course(drink, cell, MealCard.Course.BEVERAGE):
			if StationManager.garnish_from(tile, meal, drink):
				return
