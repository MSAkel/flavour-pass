extends TechniqueCard

## Pays after the cards: +1 Mult for each upgraded card on the board.
const MULT_PER_UPGRADED_CARD := 1.0


func on_station_finished(ctx: TechniqueContext) -> void:
	if ctx.map == null:
		return
	var upgraded := 0
	for card: TileCard in ctx.map.get_all_placed_tile_cards():
		if card.is_upgraded():
			upgraded += 1
	ctx.add_mult(MULT_PER_UPGRADED_CARD * upgraded)
