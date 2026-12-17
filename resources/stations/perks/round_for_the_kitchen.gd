extends StationPerk

## Round for the Kitchen: Beverages served here gain bonus_flavour while a Meat or Seafood Main has
## been served on another Station earlier today. One Station cooks per Turn, so "is served" reads
## today's serves (RunLedger.serves_today).
const PARTNER_FAMILIES: Array[int] = [MealCard.Family.MEAT, MealCard.Family.SEAFOOD]
@export var bonus_flavour: float = 100.0


func meal_flavour(seg: int, tile: BoardCell, meal: MealCard, _preview: bool) -> float:
	if not StationManager.meal_is_course(meal, tile, MealCard.Course.BEVERAGE):
		return 0.0
	for entry: Dictionary in RunLedger.get_serves_today():
		if int(entry.get("segment", -1)) == seg:
			continue
		if int(entry.get("course", 0)) == MealCard.Course.MAIN and int(entry.get("family", 0)) in PARTNER_FAMILIES:
			return bonus_flavour
	return 0.0
