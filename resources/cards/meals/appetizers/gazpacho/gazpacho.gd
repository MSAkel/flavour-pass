extends MealCard

## Mains served later this Day gain +5 Flavour for each different Vegetable or Fruit on this Meal's Station.
const FLAVOUR_PER_CARD := 5.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func serve_boosts(tile: BoardCell) -> Array:
	var ids := {}
	if tile != null:
		for card: TileCard in _filter_tile_cards_by_kind(_station_cards(tile), [TAG_VEGETABLE, TAG_FRUIT]):
			ids[card.id] = true
	if ids.is_empty():
		return []
	return [serve_boost("main", FLAVOUR_PER_CARD * float(ids.size()), 0.0)]
