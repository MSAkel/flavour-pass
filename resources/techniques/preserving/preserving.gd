extends TechniqueCard

## Garnish still waiting on a board card at Day end (not used up yet) stays on it for the next Day
## instead of being cleared (StationManager.on_day_ended). Only cards that stay on the board overnight
## keep it: locked cards and Meals; the Night sends the rest back to the deck without their Garnish.


func keeps_garnish_overnight(ctx: TechniqueContext, tile: BoardCell, _card: TileCard) -> bool:
	ctx.pulse(tile)
	return true
