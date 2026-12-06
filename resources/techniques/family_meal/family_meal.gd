extends TechniqueCard

## +2 Mult each time a Meal is served, paid on the Meal (during the cards).
const MULT_PER_MEAL := 2.0


func on_meal_served(ctx: TechniqueContext, tile: BoardCell, _meal: TileCard) -> void:
	if ctx.is_on_station(tile):
		ctx.add_mult(MULT_PER_MEAL)
