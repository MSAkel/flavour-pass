extends StationPerk

## Matching Meals served pay extra Gold and/or Mult (Fine Pastry, Cocktail Sauce, Roast Potatoes, the
## Sauce Station's next-station Mult, Fine Wine). Mult scales with the Meal's trigger like its own output.
enum Scope { THIS_STATION, NEXT_STATION, ANY_STATION }

@export var bonus_gold: int = 0
@export var bonus_mult: float = 0.0
## The bonus only pays while a station of this type is on the board.
@export var requires_type_id: String = ""
## Where the served Meal must be, from this perk's station.
@export var scope: Scope = Scope.THIS_STATION


func on_meal_served(seg: int, meal_seg: int, tile: BoardCell, meal: MealCard) -> void:
	if not _in_scope(seg, meal_seg) or not matches_meal(meal, tile):
		return
	if not requires_type_id.is_empty() and not StationManager.is_type_present(requires_type_id):
		return
	if bonus_gold > 0:
		meal.add_gold(tile, bonus_gold, false)
	if not is_zero_approx(bonus_mult):
		meal.add_additive_mult(tile, bonus_mult)


func _in_scope(seg: int, meal_seg: int) -> bool:
	match scope:
		Scope.NEXT_STATION:
			return meal_seg >= 0 and meal_seg == StationManager.next_segment(seg)
		Scope.ANY_STATION:
			return true
	return meal_seg == seg


## Bonuses pay on serve, so they are not an output scale on the station.
func output_scale_on_station(_seg: int, _tile: BoardCell, _card: TileCard) -> float:
	return 1.0
