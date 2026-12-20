extends TechniqueCard

## After the cards: x(1 + 0.2 for each card lock the last Night left unused,
## NightManager.unused_locks). Nothing on Day 1, before any Night.
const XMULT_PER_LOCK := 0.2


func on_station_finished(ctx: TechniqueContext) -> void:
	var unused := NightManager.unused_locks
	if unused > 0:
		ctx.multiply_mult(1.0 + XMULT_PER_LOCK * unused)


## At the Night it shows tonight's locks left, so the player sees what tomorrow pays as they lock.
func get_progress_text() -> String:
	var unused := NightManager.locks_left() if RoundFlow.is_in_night() else NightManager.unused_locks
	return "x%.1f" % (1.0 + XMULT_PER_LOCK * unused)
