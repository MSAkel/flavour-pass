extends StationPerk

## Matching Meals (target_meal_families) served on the next Station by board position gain
## bonus_mult +Mult, Garnished with the Meal like its own output.
@export var bonus_mult: float = 2.0


func on_meal_served(seg: int, meal_seg: int, tile: BoardCell, meal: MealCard) -> void:
	if meal_seg < 0 or meal_seg != StationManager.next_segment(seg) or not matches_meal(meal, tile):
		return
	meal.add_additive_mult(tile, bonus_mult)


## The bonus pays on serve, so it is not an output scale on the station.
func output_scale_on_station(_seg: int, _tile: BoardCell, _card: TileCard) -> float:
	return 1.0
