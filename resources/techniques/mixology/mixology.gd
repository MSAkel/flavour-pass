extends TechniqueCard

## +2 Flavour on each Beverage served, paid on the Meal (during the cards). Retriggered serves count.
const FLAVOUR_PER_BEVERAGE := 2


func on_meal_served(ctx: TechniqueContext, _tile: BoardCell, meal: TileCard) -> void:
	if meal.has_ingredient_tag(TileCard.TAG_BEVERAGE):
		ctx.add_flavour(FLAVOUR_PER_BEVERAGE)
