extends MealCard

## +20 Flavour while the Cheese on its Station is upgraded. Untuned.
const CHEESE_ID := "cheese"
const UPGRADED_CHEESE_FLAVOUR := 20


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var flavour := 0
	if tile != null:
		for card: TileCard in _own_station_cards(tile):
			if card.id == CHEESE_ID and card.is_upgraded():
				flavour = UPGRADED_CHEESE_FLAVOUR
	return {"flavour": flavour, "additive_mult": _get_production_amount()}
