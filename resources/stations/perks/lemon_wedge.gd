extends StationPerk

## Lemon Wedge: the first matching Ingredient to trigger here each Hour Garnishes a Beverage here.


func after_card_triggered(seg: int, tile: BoardCell, card: TileCard) -> void:
	if card.type != TileCard.TileCardType.INGREDIENT or not matches(card):
		return
	var state := StationManager.get_state(seg)
	if state.get("hour_lemon_wedge", false):
		return
	for cell: BoardCell in StationManager.meal_cells(seg):
		var drink := cell.active_tile_card as MealCard
		if StationManager.meal_is_course(drink, cell, MealCard.Course.BEVERAGE):
			if StationManager.garnish_from(tile, card, drink):
				state["hour_lemon_wedge"] = true
				return
