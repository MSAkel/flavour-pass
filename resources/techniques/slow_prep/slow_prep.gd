extends TechniqueCard

## Each play onto a Station that cooks in a later Turn today is noted; at Day end each noted spot still
## holding a card that can be upgraded has a 1 in ONE_IN chance to be upgraded. One roll per play,
## merges included. Untuned.
const ONE_IN := 4


func on_card_played(ctx: TechniqueContext, tile: BoardCell, _merged: bool, _completed_meals: Array[BoardCell]) -> void:
	if ctx.map == null or not _cooks_later_today(ctx, ctx.map.get_segment_index(tile.coordinates)):
		return
	var noted: Array = run_state.get_or_add("noted", [])
	noted.append([tile.coordinates.x, tile.coordinates.y])
	ctx.pulse(tile)


func on_day_ended(ctx: TechniqueContext) -> void:
	var noted: Array = run_state.get("noted", [])
	run_state.erase("noted")
	if ctx.map == null:
		return
	var rng := ctx.rng("slow_prep")
	for at: Array in noted:
		var tile: BoardCell = ctx.map.map_data.get(Vector2i(int(at[0]), int(at[1])))
		if tile == null or tile.active_tile_card == null or not tile.active_tile_card.can_upgrade():
			continue
		if rng.randi_range(1, ONE_IN) != 1:
			continue
		CondimentBoardEffects.upgrade_placed_at(tile)
		ctx.pulse(tile)


## True when segment cooks in a Turn after the current one today. A play lands before its Turn
## cooks, so this Turn's own Station does not count.
func _cooks_later_today(ctx: TechniqueContext, segment: int) -> bool:
	for hour in range(GameManager.get_turn_number() + 1, GameManager.get_max_turns_per_round() + 1):
		if ctx.map.get_cooking_segment_for_hour(hour) == segment:
			return true
	return false
