extends TechniqueCard

## Each time the Saucier Station cooks (the cooking Station's type, setup met or not), a random
## Condiment joins the belt. Nothing when the belt is full. Untuned.
const STATION_TYPE_ID := "saucier_station"


func on_turn_ended(ctx: TechniqueContext) -> void:
	if ctx.station < 0 or StationManager.get_station_type_id(ctx.station) != STATION_TYPE_ID:
		return
	if not CondimentManager.can_add():
		return
	var drawn := CondimentCatalog.draw_unique(1, ctx.rng("sauce_prep"), CondimentCatalog.PACK_ID)
	if drawn.is_empty() or not CondimentManager.add_condiment(drawn[0]):
		return
	ctx.pulse()
