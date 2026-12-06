extends TechniqueCard

## A play that completes a Meal's recipe on its Station Garnishes that Meal.


func on_card_played(ctx: TechniqueContext, _tile: BoardCell, _merged: bool, completed_meals: Array[BoardCell]) -> void:
	for meal_cell: BoardCell in completed_meals:
		if meal_cell.active_tile_card != null and meal_cell.active_tile_card.add_garnish():
			ctx.garnish_landed(meal_cell)
