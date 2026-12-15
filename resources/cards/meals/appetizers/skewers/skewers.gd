extends MealCard

## Meat Mains served later this Day gain +1 Mult for each Meat on this Meal's Station.
const MULT_PER_MEAT := 1.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func serve_boosts(tile: BoardCell) -> Array:
	var meats := _count_station_cards_by_kind(tile, TAG_MEAT) if tile != null else 0
	if meats <= 0:
		return []
	return [serve_boost("meat_main", 0.0, MULT_PER_MEAT * float(meats))]


func get_trigger_preview_coords(hover_tile: BoardCell) -> Array[Vector2i]:
	var coords := super.get_trigger_preview_coords(hover_tile)
	coords.append_array(_coords_for_cards_by_kind(hover_tile, TAG_MEAT, QueryScope.SAME_SEGMENT))
	return coords
