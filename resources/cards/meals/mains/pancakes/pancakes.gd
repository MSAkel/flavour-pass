extends MealCard

## +1 Mult for each Day it has been on the board (max +8). The Day it is placed counts as the first.
const MULT_PER_DAY := 1.0
const MAX_DAYS := 8
const DAYS_KEY := "days_on_board"


func _meal_outputs(_tile: BoardCell, _preview: bool) -> Dictionary:
	var days := mini(1 + int(perk_growth.get(DAYS_KEY, 0)), MAX_DAYS)
	return {"additive_mult": _get_production_amount() + MULT_PER_DAY * float(days)}


func on_night_passed() -> void:
	perk_growth[DAYS_KEY] = int(perk_growth.get(DAYS_KEY, 0)) + 1
