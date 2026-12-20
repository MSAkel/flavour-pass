extends TechniqueCard

## After the cards: x(1 + 0.5 for each empty Technique seat), additive like every "for each" xMult
## (one empty seat x1.5, two x2, three x2.5).
const XMULT_PER_EMPTY := 0.5


func on_station_finished(ctx: TechniqueContext) -> void:
	var empty := 0
	for seat in TechniqueManager.SLOT_COUNT:
		if TechniqueManager.get_technique(seat) == null:
			empty += 1
	if empty > 0:
		ctx.multiply_mult(1.0 + XMULT_PER_EMPTY * empty)
