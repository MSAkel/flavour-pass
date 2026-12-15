extends MealCard

## The next Meal served this Day gains +1 Mult for each Seasoning on this Meal's Station.
const MULT_PER_SEASONING := 1.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func serve_boosts(tile: BoardCell) -> Array:
	var count := 0
	if tile != null:
		count = _filter_tile_cards_by_kind(_station_cards(tile), TAG_SEASONING).size()
	if count <= 0:
		return []
	return [serve_boost("next_meal", 0.0, MULT_PER_SEASONING * float(count))]


func get_trigger_preview_coords(hover_tile: BoardCell) -> Array[Vector2i]:
	var coords := super.get_trigger_preview_coords(hover_tile)
	coords.append_array(_coords_for_cards_by_kind(hover_tile, TAG_SEASONING, QueryScope.SAME_SEGMENT))
	return coords
