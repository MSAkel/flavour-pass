extends TechniqueCard

## At the end of each Turn, every card on the board holding a Garnish it did not use this Turn (it
## never triggered with it) gains one more stack, ignoring the stack cap. Runs before the Turn's
## Garnish clean-up, so the stack is there for the next Turn.


func on_turn_ended(ctx: TechniqueContext) -> void:
	if ctx.map == null:
		return
	# Every seated card: get_all_placed_tile_cards leaves out the Stations that aren't cooking.
	for cell: BoardCell in ctx.map.get_all_cells_with_cards():
		var card := cell.active_tile_card
		if card.garnish_stacks <= 0 or card.hour_was_garnished:
			continue
		if card.add_garnish(true):
			ctx.garnish_landed(cell)
