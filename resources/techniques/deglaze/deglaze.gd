extends TechniqueCard

## Grows for the rest of the run each time any card is destroyed. Pays after the cards.
const MULT_PER_DESTROY := 1.0


func on_station_finished(ctx: TechniqueContext) -> void:
	ctx.add_mult(run_total("mult"))


func on_card_destroyed(ctx: TechniqueContext, tile: BoardCell, _card: TileCard) -> void:
	ctx.grow("mult", MULT_PER_DESTROY, tile)


func get_progress_text() -> String:
	return "%s {mult}" % format_total(run_total("mult"))
