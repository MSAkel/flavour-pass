extends MealCard

## +2 Mult for each Turn this Day before its Station cooks (cook order). Doubled on a Roasting Station.
const MULT_PER_TURN := 2.0
const ROASTING_ID := "roasting_station"
const ROASTING_SCALE := 2.0


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	var bonus := MULT_PER_TURN * float(_turns_before_cook(tile))
	if tile != null and tile.map != null and StationManager.get_station_type_id(_get_segment_index(tile)) == ROASTING_ID:
		bonus *= ROASTING_SCALE
	return {"additive_mult": _get_production_amount() + bonus}
