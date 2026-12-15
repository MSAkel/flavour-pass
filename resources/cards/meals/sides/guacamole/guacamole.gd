extends MealCard

## Gives the other Meal on its Station +30 Flavour on each of that Meal's triggers.
const FLAVOUR := 30.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func side_flavour_for(receiver: MealCard) -> float:
	return FLAVOUR if receiver != null else 0.0
