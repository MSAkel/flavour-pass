extends TechniqueCard

## When a Main is served, 1 in ODDS: a Side, Beverage or Appetizer on any Station (not the Meal just
## served) is served once more, even on a Station not cooking this Turn. A serve it caused does not roll.
const ODDS := 6
const COURSES: Array[int] = [MealCard.Course.SIDE, MealCard.Course.BEVERAGE, MealCard.Course.APPETIZER]


func on_meal_served(ctx: TechniqueContext, tile: BoardCell, meal: TileCard) -> void:
	if ctx.map == null or ctx.is_technique_caused_activation():
		return
	var served := meal as MealCard
	if served == null or not StationManager.meal_is_course(served, tile, MealCard.Course.MAIN):
		return
	if ctx.rng("serve").randi_range(1, ODDS) != 1:
		return
	var candidates: Array[TileCard] = []
	for seg in StationManager.get_station_count():
		for cell: BoardCell in StationManager.meal_cells(seg):
			var other := cell.active_tile_card as MealCard
			if other == meal or not other.is_serving(cell):
				continue
			for course: int in COURSES:
				if StationManager.meal_is_course(other, cell, course):
					candidates.append(other)
					break
	if candidates.is_empty():
		return
	ctx.serve_from_any_station(candidates[ctx.rng("pick").randi_range(0, candidates.size() - 1)])
