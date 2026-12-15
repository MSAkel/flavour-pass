extends MealCard

## Meals whose recipe names Pasta, served later this Day, gain +3 Mult.
const PASTA_MULT := 3.0


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	return {"additive_mult": _get_production_amount()}


func serve_boosts(_tile: BoardCell) -> Array:
	return [serve_boost("pasta", 0.0, PASTA_MULT)]
