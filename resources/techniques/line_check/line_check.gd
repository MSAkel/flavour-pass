extends TechniqueCard

## +2 Mult for each perk held (PerkManager: Station level picks and event-Day perks; Chef de Cuisine
## keeps both Station pick options, so it pays more there). Untuned.
const MULT_PER_PICK := 2.0


func on_station_finished(ctx: TechniqueContext) -> void:
	ctx.add_mult(MULT_PER_PICK * float(PerkManager.owned_ids.size()))
