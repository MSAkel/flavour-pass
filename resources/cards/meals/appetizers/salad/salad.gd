extends MealCard

## The next Main served this Day gains x0.5 of the Flavour the Vegetables on this Meal's Station paid
## this Turn.
const VEGETABLE_SHARE := 0.5


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func serve_boosts(tile: BoardCell) -> Array:
	var vegetables := float(_station_flavour_for_kind(tile, TAG_VEGETABLE, false)) if tile != null else 0.0
	var flavour := float(int(round(vegetables * VEGETABLE_SHARE)))
	if flavour <= 0.0:
		return []
	return [serve_boost("next_main", flavour, 0.0)]
