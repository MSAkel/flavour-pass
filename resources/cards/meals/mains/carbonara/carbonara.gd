extends MealCard

## +10 Flavour for each Grain or Dairy card on its Station, doubled if a Garlic Bread was served earlier
## this Day.
const FLAVOUR_PER_CARD := 10.0
const GARLIC_BREAD_ID := "garlic_bread"
const GARLIC_BREAD_SCALE := 2.0


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var count := 0
	if tile != null:
		count = _filter_tile_cards_by_kind(_station_cards(tile), [TAG_GRAIN, TAG_DAIRY]).size()
	var flavour := FLAVOUR_PER_CARD * float(count)
	if _served_earlier_today_by_id(GARLIC_BREAD_ID) > 0:
		flavour *= GARLIC_BREAD_SCALE
	return {"flavour": int(round(flavour)), "additive_mult": _get_production_amount()}


func get_trigger_preview_coords(hover_tile: BoardCell) -> Array[Vector2i]:
	var coords := super.get_trigger_preview_coords(hover_tile)
	coords.append_array(_coords_for_cards_by_kind(hover_tile, [TAG_GRAIN, TAG_DAIRY], QueryScope.SAME_SEGMENT))
	return coords
