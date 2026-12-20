extends TechniqueCard

## When the Day starts (Service, after Prep placed the Meals) one random Meal on the board is upgraded
## until the Day ends: it counts as upgraded while its recipe is complete (MealCard.is_upgraded_at),
## so it gets MealCard.UPGRADED_MULT_SCALE. The pick is its spot, kept in run_state so a save holds it.
const PICK_KEY := "upgraded_meal"


func on_day_started(ctx: TechniqueContext) -> void:
	run_state.erase(PICK_KEY)
	if ctx.map == null:
		return
	var meals: Array[BoardCell] = []
	for seg in StationManager.get_station_count():
		meals.append_array(StationManager.meal_cells(seg))
	if meals.is_empty():
		return
	var tile := meals[ctx.rng("pick").randi_range(0, meals.size() - 1)]
	run_state[PICK_KEY] = [tile.coordinates.x, tile.coordinates.y]
	tile.refresh_tile_card_visual_state()
	ctx.pulse(tile)


func on_day_ended(ctx: TechniqueContext) -> void:
	var tile := _picked_tile(ctx.map)
	run_state.erase(PICK_KEY)
	if tile != null:
		tile.refresh_tile_card_visual_state()


func upgrades_meal(ctx: TechniqueContext, tile: BoardCell, _meal: TileCard) -> bool:
	return tile != null and tile == _picked_tile(ctx.map)


func _picked_tile(map: Board) -> BoardCell:
	var at: Array = run_state.get(PICK_KEY, [])
	if map == null or at.size() != 2:
		return null
	return map.map_data.get(Vector2i(int(at[0]), int(at[1])))
