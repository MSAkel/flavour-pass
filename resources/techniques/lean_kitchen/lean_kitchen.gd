extends TechniqueCard

## After the cards: x(1 + 0.1 for each card destroyed this run: board destroys, the removal service,
## event perks; RunLedger.cards_destroyed).
const XMULT_PER_CARD := 0.1


func on_station_finished(ctx: TechniqueContext) -> void:
	var destroyed := RunLedger.cards_destroyed
	if destroyed > 0:
		ctx.multiply_mult(1.0 + XMULT_PER_CARD * destroyed)


func get_progress_text() -> String:
	return "x%.1f" % (1.0 + XMULT_PER_CARD * RunLedger.cards_destroyed)
