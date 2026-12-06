extends TechniqueCard

## Pays gold each time any card is destroyed.
const GOLD_PER_DESTROY := 2


func on_card_destroyed(ctx: TechniqueContext, _tile: BoardCell, _card: TileCard) -> void:
	ctx.add_gold(GOLD_PER_DESTROY)
