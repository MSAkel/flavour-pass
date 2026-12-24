extends TechniqueCard

## Pays after the cards: +2 Mult for each card on the board holding a Garnish.
const MULT_PER_GARNISHED := 2.0


func on_station_finished(ctx: TechniqueContext) -> void:
	if ctx.map == null:
		return
	var garnished := 0
	# Every seated card: get_all_placed_tile_cards leaves out the Stations that aren't cooking.
	for cell: BoardCell in ctx.map.get_all_cells_with_cards():
		if cell.active_tile_card.is_garnished:
			garnished += 1
	ctx.add_mult(MULT_PER_GARNISHED * garnished)
