extends MealCard

## On every trigger with its recipe complete it Garnishes itself once for each different Seafood on
## its Station (the Garnish stack cap still applies), then passes its Garnish stacks to the next
## Seafood Meal served this Day.


func _before_trigger(tile: BoardCell) -> void:
	super._before_trigger(tile)
	if not is_recipe_ready(tile):
		return
	for _i in _different_seafood(tile):
		if not add_garnish():
			break


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func serve_boosts(_tile: BoardCell) -> Array:
	if garnish_stacks <= 0:
		return []
	return [serve_boost("next_seafood", 0.0, 0.0, garnish_stacks)]


func _different_seafood(tile: BoardCell) -> int:
	var ids := {}
	for card: TileCard in _filter_tile_cards_by_kind(_station_cards(tile), TAG_SEAFOOD):
		ids[card.id] = true
	return ids.size()
