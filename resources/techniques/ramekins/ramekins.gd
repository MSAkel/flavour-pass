extends TechniqueCard

## The bonus lands on the station of the next Meal, whichever row that is.
const MULT_FOR_NEXT_MEAL := 3.0
const PENDING_KEY := "ramekins_pending"


func on_meal_served(ctx: TechniqueContext, tile: BoardCell, meal: TileCard) -> void:
	if ctx.map == null:
		return
	if int(run_state.get(PENDING_KEY, 0)) > 0:
		run_state[PENDING_KEY] = 0
		_pay(ctx, tile)
	if not ctx.is_on_station(tile) or not (meal is MealCard):
		return
	if StationManager.meal_gives_to_next_station(meal as MealCard):
		run_state[PENDING_KEY] = 1


func _pay(ctx: TechniqueContext, tile: BoardCell) -> void:
	var segment := ctx.map.get_segment_index(tile.coordinates)
	ctx.map.add_turn_additive_mult_for_segment(segment, MULT_FOR_NEXT_MEAL)
	if not PlaytestContext.skip_presentation:
		ctx.map.create_floating_text(
			ctx.map.floating_text_position_for_cell(tile.coordinates),
			CountingNumber.format_additive_mult(MULT_FOR_NEXT_MEAL),
			TechniqueContext.MULT_COLOR,
			TileCard.ICON_MULT
		)
	ctx.pulse(tile)
