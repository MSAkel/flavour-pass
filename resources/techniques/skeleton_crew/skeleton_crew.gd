extends TechniqueCard

## After the cards: x(1 + 0.25 for each empty Technique seat), additive like every "for each" xMult
## (one empty seat x1.25, two x1.5, three x1.75).
const XMULT_PER_EMPTY := 0.25


func on_station_finished(ctx: TechniqueContext) -> void:
	var empty := 0
	for seat in TechniqueManager.SLOT_COUNT:
		if TechniqueManager.get_technique(seat) == null:
			empty += 1
	if empty > 0:
		ctx.multiply_mult(1.0 + XMULT_PER_EMPTY * empty)
