extends MealCard

## Mains and Sides on its Station, and on Stations that cook after it served today, gain +10 Flavour.
const FLAVOUR := 10.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func reach_flavour_for(receiver: MealCard) -> float:
	if receiver != null and (receiver.course == Course.MAIN or receiver.course == Course.SIDE):
		return FLAVOUR
	return 0.0
