extends TechniqueCard

## After the cards: x(1 + 0.1 for each locked card on the board: last Night's locks still there,
## NightManager.locked_coords).
const XMULT_PER_CARD := 0.1


func on_station_finished(ctx: TechniqueContext) -> void:
	var locked := NightManager.locked_coords.size()
	if locked > 0:
		ctx.multiply_mult(1.0 + XMULT_PER_CARD * locked)


func get_progress_text() -> String:
	return "x%.1f" % (1.0 + XMULT_PER_CARD * NightManager.locked_coords.size())
