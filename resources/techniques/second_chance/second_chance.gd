extends TechniqueCard

## When a Meal fails (fires without its recipe), +1 Mult to this Turn, paid at once (during the cards,
## like other per-card payouts).
const MULT_PER_FAIL := 1.0


func on_meal_failed(ctx: TechniqueContext, _tile: BoardCell, _meal: TileCard) -> void:
	ctx.add_mult(MULT_PER_FAIL)
