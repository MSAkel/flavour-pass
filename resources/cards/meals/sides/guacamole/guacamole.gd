extends MealCard

## Each serve leaves the next Station (board position) +2 Mult for each Meal that would be served
## there, added to that Station when it starts cooking. It goes on the Station, not on a Meal.
const MULT_PER_MEAL := 2.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func gives_to_next_station() -> bool:
	return true


func _leave_next_station_gift(_tile: BoardCell, target: int) -> void:
	RunLedger.add_next_station_gift(target, id, NextStationGift.Kind.STATION, _activation_output_scale)


func next_station_mult(map: Board, segment: int) -> float:
	var serving := 0
	for cell: BoardCell in MealRules.meals_on_segment(map, segment):
		var meal := cell.active_tile_card as MealCard
		if meal != null and meal.is_serving(cell):
			serving += 1
	return MULT_PER_MEAL * float(serving)
