extends StationPerk

## Surf & Turf: Seafood meals here gain output_scale while a Meat meal is being served on a Grilling
## Station.
const GRILL_TYPE_ID := "grilling_station"


func output_scale_on_station(_seg: int, tile: BoardCell, card: TileCard) -> float:
	var meal := card as MealCard
	if meal == null or not StationManager.meal_in_family(meal, MealCard.Family.SEAFOOD):
		return 1.0
	for grill: int in StationManager.segments_of_type(GRILL_TYPE_ID):
		for cell: BoardCell in StationManager.meal_cells(grill):
			var other := cell.active_tile_card as MealCard
			if other.is_serving(cell) and StationManager.meal_in_family(other, MealCard.Family.MEAT):
				return output_scale
	return 1.0
