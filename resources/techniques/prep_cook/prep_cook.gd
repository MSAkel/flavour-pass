extends TechniqueCard

## +10 Flavour for each Ingredient on the cooking Station, after the cards.
const FLAVOUR_PER_INGREDIENT := 10


func on_station_finished(ctx: TechniqueContext) -> void:
	var ingredients := ctx.station_cards(TileCard.TileCardType.INGREDIENT)
	ctx.add_flavour(FLAVOUR_PER_INGREDIENT * ingredients.size())
