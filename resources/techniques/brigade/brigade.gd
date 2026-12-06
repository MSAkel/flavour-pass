extends TechniqueCard

## Pays after the cards: +3 Mult for each other seated Technique with Brigade's rarity (Uncommon).
const MULT_PER_MATCH := 3.0


func on_station_finished(ctx: TechniqueContext) -> void:
	var matches := 0
	for seat in TechniqueManager.SLOT_COUNT:
		var other := TechniqueManager.get_technique(seat)
		if seat != ctx.slot and other != null and other.rarity == rarity:
			matches += 1
	ctx.add_mult(MULT_PER_MATCH * matches)
