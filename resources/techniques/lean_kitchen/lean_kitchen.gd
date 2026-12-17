extends TechniqueCard

## After the cards: x(1 + 0.1 for each card destroyed this run), board and deck alike
## (RunLedger.cards_destroyed: Bin It, Nose to Tail, the removal service, event perks).
const XMULT_PER_CARD := 0.1


func on_station_finished(ctx: TechniqueContext) -> void:
	ctx.multiply_mult(1.0 + XMULT_PER_CARD * float(RunLedger.cards_destroyed))
