extends StationPerk

## Round for the Kitchen: Beverages served on this station gain bonus_flavour when a Meat or Seafood
## Main was served on another station earlier today (RunLedger.serves_today).
@export var bonus_flavour: float = 100.0


func meal_flavour(seg: int, tile: BoardCell, meal: MealCard, _preview: bool) -> float:
	if not StationManager.meal_is_course(meal, tile, MealCard.Course.BEVERAGE):
		return 0.0
	for serve: Dictionary in RunLedger.serves_today:
		if int(serve.get("segment", -1)) == seg or int(serve.get("course", -1)) != MealCard.Course.MAIN:
			continue
		if int(serve.get("family", -1)) in [MealCard.Family.MEAT, MealCard.Family.SEAFOOD]:
			return bonus_flavour
	return 0.0
