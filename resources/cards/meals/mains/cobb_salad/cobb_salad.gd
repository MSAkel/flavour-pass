extends MealCard

## +1 Mult for each different Ingredient kind on its Station, and x1.25 Mult with 5 or more kinds.
const MULT_PER_KIND := 1.0
const XMULT_KINDS := 5
const XMULT := 1.25


func _meal_outputs(tile: BoardCell, _preview: bool) -> Dictionary:
	if tile == null or tile.map == null:
		return {"additive_mult": _get_production_amount()}
	var kinds := _station_ingredient_kinds(tile).size()
	var out := {"additive_mult": _get_production_amount() + MULT_PER_KIND * float(kinds)}
	if kinds >= XMULT_KINDS:
		out["multiplicative_mult"] = XMULT
	return out
