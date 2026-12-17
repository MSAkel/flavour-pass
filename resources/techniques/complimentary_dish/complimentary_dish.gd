extends TechniqueCard

## When a Meal is served (not by a Technique), a 1 in CHANCE_IN roll serves a random Side, Beverage
## or Appetizer from any Station, the cooking one included (not the Meal just served). A Meal on a
## Station that isn't cooking fires as a guest (Board.allow_guest_trigger) and scores on its own
## Station's row, which counts toward the Turn like the rest. Its recipe must be ready.
const CHANCE_IN := 6
const COURSES: Array[int] = [MealCard.Course.SIDE, MealCard.Course.BEVERAGE, MealCard.Course.APPETIZER]


func on_meal_served(ctx: TechniqueContext, tile: BoardCell, meal: TileCard) -> void:
	if ctx.map == null or ctx.is_technique_caused_activation():
		return
	var rng := ctx.rng("complimentary")
	if rng.randi_range(1, CHANCE_IN) != 1:
		return
	var candidates: Array[BoardCell] = []
	for seg in ctx.map.get_segment_count():
		if ctx.map.is_segment_resolved(seg):
			continue
		for cell: BoardCell in StationManager.meal_cells(seg):
			var other := cell.active_tile_card as MealCard
			if other == null or cell == tile or other == meal or not ctx.map.is_tile_card_present(cell):
				continue
			if _is_course(other, cell) and other.is_serving(cell):
				candidates.append(cell)
	if candidates.is_empty():
		return
	var pick := candidates[rng.randi_range(0, candidates.size() - 1)]
	ctx.map.allow_guest_trigger(pick)
	var cards: Array[TileCard] = [pick.active_tile_card]
	if ctx.queue_triggers(cards) == 0:
		ctx.map.end_guest_trigger(pick)


func _is_course(meal: MealCard, cell: BoardCell) -> bool:
	for course: int in COURSES:
		if StationManager.meal_is_course(meal, cell, course):
			return true
	return false
