extends TechniqueCard

## Makes its own upgraded cards, so it works without Star Anise or duplicates. Pays after the cards.
## Untuned.
const MULT_PER_UPGRADED := 2.0
## At Day end, 1 in DAY_END_ONE_IN chance one random board card that can still be upgraded is upgraded.
const DAY_END_ONE_IN := 3


func on_station_finished(ctx: TechniqueContext) -> void:
	var upgraded := 0
	for card: TileCard in ctx.station_cards():
		if card.is_upgraded():
			upgraded += 1
	ctx.add_mult(MULT_PER_UPGRADED * upgraded)


func on_day_ended(ctx: TechniqueContext) -> void:
	if ctx.map == null:
		return
	var rng := ctx.rng("haute_cuisine")
	if rng.randi_range(1, DAY_END_ONE_IN) != 1:
		return
	var cards: Array[TileCard] = []
	for card: TileCard in ctx.map.get_all_placed_tile_cards():
		if card.can_upgrade():
			cards.append(card)
	if cards.is_empty():
		return
	var picked := RunRng.pick_random_placed_tile_card(cards, rng, ctx.map)
	var tile := ctx.map.get_cell_for_tile_card(picked)
	if tile == null:
		return
	CondimentBoardEffects.upgrade_placed_at(tile)
	ctx.pulse(tile)
