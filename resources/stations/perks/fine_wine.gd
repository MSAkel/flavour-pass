extends StationPerk

## Fine Wine: Wine served on any Station gives bonus_gold Gold (not scaled by Garnish).
const WINE_ID := "wine"
@export var bonus_gold: int = 1


func on_meal_served(_seg: int, _meal_seg: int, tile: BoardCell, meal: MealCard) -> void:
	if meal.id == WINE_ID and bonus_gold > 0:
		meal.add_gold(tile, bonus_gold, false)
