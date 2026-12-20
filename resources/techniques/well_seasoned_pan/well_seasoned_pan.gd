extends TechniqueCard

## At Day end every locked Kitchenware on the board (last Night's locks still there,
## NightManager.is_locked) gains +5 Flavour for the run (TileCard.add_run_flavour). The Flavour stays
## on that placed card and pays each time it triggers.
const FLAVOUR_PER_DAY := 5.0


func on_day_ended(ctx: TechniqueContext) -> void:
	if ctx.map == null:
		return
	for card: TileCard in ctx.map.get_all_placed_tile_cards(TileCard.TileCardType.KITCHENWARE):
		var tile := ctx.map.get_cell_for_tile_card(card)
		if tile == null or not NightManager.is_locked(tile.coordinates):
			continue
		card.add_run_flavour(FLAVOUR_PER_DAY)
		tile.refresh_tile_card_visual_state()
		ctx.pulse(tile)
